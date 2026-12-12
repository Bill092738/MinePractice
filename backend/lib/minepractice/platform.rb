# frozen_string_literal: true

require "rbconfig"

module MinePractice
  # The OS and CPU we run on, in the vocabulary of Mojang's version files.
  #
  # +os+ is "linux", "windows" or "osx" (what library and argument rules use);
  # +arch+ is "x86_64", "x86" or "arm64".
  Platform = Data.define(:os, :arch, :os_version) do
    def self.current
      new(os: detect_os(RbConfig::CONFIG["host_os"]),
          arch: detect_arch(RbConfig::CONFIG["host_cpu"]),
          os_version: detect_os_version)
    end

    def self.detect_os(host_os)
      case host_os
      when /mswin|mingw|cygwin/ then "windows"
      when /darwin/ then "osx"
      else "linux"
      end
    end

    def self.detect_arch(host_cpu)
      case host_cpu
      when /x86_64|amd64|x64/ then "x86_64"
      when /aarch64|arm64/ then "arm64"
      when /i[3-6]86|x86/ then "x86"
      else host_cpu
      end
    end

    def self.detect_os_version
      require "etc"
      Etc.uname[:release].to_s
    rescue StandardError
      ""
    end

    def windows? = os == "windows"

    # Bits for the "${arch}" placeholder in old native classifiers, e.g. "natives-windows-${arch}".
    def bits = arch == "x86" ? "32" : "64"

    # Separator between classpath entries.
    def classpath_separator = windows? ? ";" : ":"

    # The key for this platform in Mojang's Java runtime manifest.
    def java_runtime_key
      case [os, arch]
      in ["linux", "x86"] then "linux-i386"
      in ["linux", _] then "linux"
      in ["windows", "x86"] then "windows-x86"
      in ["windows", "arm64"] then "windows-arm64"
      in ["windows", _] then "windows-x64"
      in ["osx", "arm64"] then "mac-os-arm64"
      in ["osx", _] then "mac-os"
      end
    end
  end
end
