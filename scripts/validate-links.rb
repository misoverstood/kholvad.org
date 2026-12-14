# Checks _data/links.yml before it reaches visitors.
# Runs in the Link check workflow; uses only Ruby's standard library.
# Usage: ruby scripts/validate-links.rb [path]   (default: _data/links.yml)
# Exit code 0 = valid, 1 = errors found. Warnings never fail the run.

require "yaml"
require "uri"

PATH = ARGV[0] || "_data/links.yml"
SECTIONS = %w[toronto ontario canada].freeze
LINK_KEYS = %w[name url directory].freeze

errors = []
warnings = []

begin
  data = YAML.safe_load(File.read(PATH, encoding: "UTF-8"), permitted_classes: [], aliases: false)
rescue Psych::SyntaxError => e
  puts "::error file=#{PATH},line=#{e.line}::YAML syntax error: #{e.problem} #{e.context}".strip
  exit 1
rescue Psych::Exception => e
  puts "::error file=#{PATH}::YAML not allowed: #{e.message}"
  exit 1
end

unless data.is_a?(Array)
  puts "::error file=#{PATH}::Top level must be a list of sections"
  exit 1
end

found = data.map { |s| s.is_a?(Hash) ? s["section"] : nil }
errors << "Sections must be exactly #{SECTIONS.join(', ')} in that order (found: #{found.inspect})" unless found == SECTIONS

seen_urls = {}

data.each_with_index do |sec, si|
  unless sec.is_a?(Hash)
    errors << "Section #{si + 1} is not a mapping"
    next
  end
  sname = sec["section"].to_s
  extra = sec.keys - %w[section links]
  errors << "Section '#{sname}' has unknown keys: #{extra.join(', ')}" unless extra.empty?
  links = sec["links"]
  unless links.is_a?(Array) && !links.empty?
    errors << "Section '#{sname}' has no links list"
    next
  end

  names = {}
  dir_done = false

  links.each_with_index do |l, li|
    where = "#{sname} ##{li + 1}"
    unless l.is_a?(Hash)
      errors << "#{where}: entry is not a mapping"
      next
    end
    where = "#{sname} '#{l['name']}'" if l["name"].is_a?(String)

    unknown = l.keys - LINK_KEYS
    errors << "#{where}: unknown keys #{unknown.join(', ')}" unless unknown.empty?

    name = l["name"]
    if !name.is_a?(String) || name.strip.empty?
      errors << "#{where}: name must be non-empty text (quote it in the YAML)"
    elsif name =~ /[[:cntrl:]]/ || name != name.strip
      errors << "#{where}: name has control characters or leading/trailing spaces"
    elsif names[name.downcase]
      errors << "#{where}: duplicate name in section '#{sname}'"
    else
      names[name.downcase] = true
    end

    url = l["url"]
    if !url.is_a?(String) || url.empty?
      errors << "#{where}: url is missing"
    elsif url =~ /\s|[[:cntrl:]]/
      errors << "#{where}: url contains spaces or control characters"
    else
      begin
        u = URI.parse(url)
        if u.scheme != "https"
          errors << "#{where}: url must start with https:// (got #{u.scheme.inspect})"
        elsif u.host.nil? || u.host.empty? || !u.host.include?(".")
          errors << "#{where}: url has no valid host"
        elsif u.userinfo
          errors << "#{where}: url must not contain a username or password"
        end
      rescue URI::InvalidURIError
        errors << "#{where}: url is not a valid address"
      end
      if seen_urls[url]
        errors << "#{where}: same url as #{seen_urls[url]}"
      else
        seen_urls[url] = where
      end
    end

    dir = l.key?("directory") ? l["directory"] : false
    errors << "#{where}: directory must be true or false" unless [true, false].include?(dir)
    if dir == true
      warnings << "#{where}: directory links should come first in their section" if dir_done
    else
      dir_done = true
    end
  end
end

warnings.each { |w| puts "::warning file=#{PATH}::#{w}" }
errors.each { |e| puts "::error file=#{PATH}::#{e}" }

total = data.sum { |s| s.is_a?(Hash) && s["links"].is_a?(Array) ? s["links"].size : 0 }
if errors.empty?
  puts "OK: #{total} links in #{data.size} sections, #{warnings.size} warning(s)"
  exit 0
else
  puts "FAILED: #{errors.size} error(s), #{warnings.size} warning(s)"
  exit 1
end
