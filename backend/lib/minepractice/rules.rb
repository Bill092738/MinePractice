# frozen_string_literal: true

module MinePractice
  # Evaluates the "rules" lists in version files, which decide whether a library
  # or an argument applies to this platform and these launcher features.
  #
  #   [{"action": "allow"}, {"action": "disallow", "os": {"name": "osx"}}]
  #
  # No rules means allowed. Otherwise it starts disallowed, and every rule that
  # matches sets the outcome to its action, so the last matching rule wins.
  # A rule matches when all of its conditions do:
  # - "os": "name" equals the OS, "arch" equals the CPU ("x86" means 32-bit),
  #   "version" is a regular expression matched against the OS version
  # - "features": each named feature has the given value (unknown features are false)
  module Rules
    module_function

    def allows?(rules, platform:, features: {})
      return true if rules.nil? || rules.empty?

      rules.reduce(false) do |allowed, rule|
        matches?(rule, platform, features) ? rule.fetch("action") == "allow" : allowed
      end
    end

    def matches?(rule, platform, features)
      os_matches?(rule["os"], platform) && features_match?(rule["features"], features)
    end

    def os_matches?(os, platform)
      return true if os.nil?
      return false if os["name"] && os["name"] != platform.os
      return false if os["arch"] && os["arch"] != platform.arch
      return false if os["version"] && !Regexp.new(os["version"]).match?(platform.os_version)

      true
    end

    def features_match?(wanted, features)
      return true if wanted.nil?

      wanted.all? { |name, value| (features[name.to_sym] || false) == value }
    end
  end
end
