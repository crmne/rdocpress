# frozen_string_literal: true

require "cgi/escape"
require "date"
require "fileutils"
require "json"
require "open3"
require "rubygems/version"
require "tmpdir"
require "yaml"

module Rdocpress
  # Builds a docs site with rdoc, and when versions is configured, every
  # version of it that stays online, as Jekyll VitePress's jekyll-vitepress
  # build does:
  #
  # * stable: the newest release tag, at the site root
  # * next: the checkout being built (the default branch in CI), at /next/
  # * older major lines listed under keep, such as the newest 1.x at /v1/
  #
  # Each release is checked out in a Git worktree and documented by its own
  # rdoc process with the current bundle, so rdocpress fixes reach older
  # versions too, and each version's API reference matches its own code. The
  # builds are then put together into one site.
  #
  # Without versions it runs rdoc once, so every project can publish with the
  # same command.
  class VersionedBuild
    # Raised when a build can't go on, with a message for the person running it.
    class Error < StandardError; end

    Version = Struct.new(:id, :kind, :tag, :title, :label, :path, :redirect_missing, :overlay,
                         :source, :root, :output, keyword_init: true)

    CONFIG_FILES = Config::FILE_NAMES

    def initialize(source: ".", destination: nil, baseurl: nil, rdoc_args: [], out: $stdout)
      @docs = File.expand_path(source)
      @config = Config.load(nil, base_dir: @docs)
      @destination = File.expand_path(destination || default_destination, @docs)
      @baseurl = normalize_baseurl(baseurl.nil? ? @config["baseurl"] : baseurl)
      @rdoc_args = rdoc_args
      @out = out
      @site_url = @config["url"].to_s.strip.sub(%r{/+\z}, "")
      @hooks = @config.section("build")
    end

    def run
      versions = planned_versions
      versions ? build_versions(versions) : build_single
    end

    # Builds every version, serves the site, and documents the checkout again
    # whenever one of its files changes.
    def serve(host: "127.0.0.1", port: 4000)
      versions = planned_versions
      Dir.mktmpdir("rdocpress-") do |work|
        if versions
          build_versions(versions, work)
          checkout = versions.find { |version| version.tag.nil? }
        else
          build_single
          checkout = Version.new(id: "current", kind: "current", path: "/", source: @docs, root: @docs)
        end
        watcher = checkout && watch(checkout, versions, work)
        begin
          serve_directory(host, port)
        ensure
          watcher&.kill
        end
      end
    end

    private

    attr_reader :docs, :destination, :baseurl, :hooks

    # -- Planning ---------------------------------------------------------

    def planned_versions
      settings = @config["versions"]
      return nil unless settings.is_a?(Hash) && (settings.key?("next") || settings.key?("keep") || settings.key?("stable"))

      plan(settings)
    end

    def plan(settings)
      @root = git(docs, "rev-parse", "--show-toplevel", allow_failure: true)&.strip
      return single("the docs are not in a Git checkout") unless @root && !@root.empty?

      @docs_path = relative_docs_path
      @overlay = Array(settings["overlay"])
      releases = release_tags(settings["tag_prefix"])
      stable = releases.last
      return single("there is no release tag yet") unless stable
      return single("#{stable[:tag]} has no #{CONFIG_FILES.first} at #{display_docs_path}") unless docs_at?(stable[:tag])

      versions = [stable_version(stable, setting_hash(settings["stable"]))]
      versions << next_version(setting_hash(settings["next"])) unless settings["next"] == false
      versions.concat(kept_versions(settings, releases, stable))
      versions.each { |version| version.overlay = @overlay + Array(version.overlay) }
      versions
    end

    def stable_version(release, options)
      Version.new(id: options["id"] || "stable", kind: "stable", tag: release[:tag],
                  title: title_for(options["title"], release[:version], "#{release[:version]} (stable)"),
                  label: nil, path: "/")
    end

    def next_version(options)
      Version.new(id: options["id"] || "next", kind: "next", tag: nil,
                  title: options["title"] || "Next (unreleased)", label: options.fetch("label", "Next"),
                  path: normalize_path(options["path"] || "/next/"))
    end

    def kept_versions(settings, releases, stable)
      Array(settings["keep"]).filter_map do |entry|
        entry = setting_hash(entry)
        major = Integer(entry.fetch("major") { raise Error, "Each entry under versions.keep needs a major" })
        release = releases.reverse.find { |candidate| candidate[:segments].first == major }
        next say("No #{major}.x release tag, so there is no #{major}.x version to keep") unless release
        next if release[:tag] == stable[:tag]
        next say("#{release[:tag]} has no #{CONFIG_FILES.first} at #{display_docs_path}, so it is skipped") unless docs_at?(release[:tag], entry["overlay"])

        id = entry["id"] || "v#{major}"
        Version.new(id: id, kind: "older", tag: release[:tag],
                    title: title_for(entry["title"], release[:version], release[:version]),
                    label: entry.fetch("label", id), path: normalize_path(entry["path"] || "/#{id}/"),
                    redirect_missing: entry["redirect_missing"] == true, overlay: entry["overlay"])
      end
    end

    def release_tags(prefix)
      prefix = prefix.nil? ? "v?" : Regexp.escape(prefix.to_s)
      pattern = /\A#{prefix}(\d+\.\d+\.\d+)\z/
      git(@root, "tag", "--list").lines.map(&:strip).filter_map do |tag|
        match = pattern.match(tag)
        next unless match

        version = Gem::Version.new(match[1])
        { tag: tag, version: match[1], gem_version: version, segments: version.segments }
      end.sort_by { |release| release[:gem_version] }
    end

    # Whether a release can be built: it has rdocpress settings of its own, or
    # the overlay brings them, for releases from before the switch to rdoc.
    def docs_at?(tag, overlay = nil)
      overlay = @overlay + Array(overlay)
      CONFIG_FILES.any? do |name|
        next true if overlay.include?(name)

        path = @docs_path.empty? ? name : File.join(@docs_path, name)
        git(@root, "cat-file", "-e", "#{tag}:#{path}", allow_failure: true)
      end
    end

    # -- Building ---------------------------------------------------------

    def build_single
      version = Version.new(id: "current", kind: "current", path: "/", source: docs, root: docs, output: destination)
      run_hook("before_build", version)
      guard_destination!
      FileUtils.rm_rf(destination)
      rdoc(docs, destination, nil)
      run_hook("after_build", version)
      run_hook("after_assemble", version)
      say("Built #{destination}")
    end

    def build_versions(versions, work = nil)
      return Dir.mktmpdir("rdocpress-") { |dir| build_versions(versions, dir) } unless work

      begin
        versions.each do |version|
          prepare_source(version, work)
          build_version(version, versions)
        end
        assemble(versions)
      ensure
        versions.each { |version| remove_worktree(version) }
      end
      say("Built #{versions.map { |version| "#{version.path} = #{version.tag || 'this checkout'}" }.join(', ')} into #{destination}")
    end

    def prepare_source(version, work)
      version.output = File.join(work, "out", version.id)
      unless version.tag
        version.root = @root
        version.source = docs
        return
      end

      version.root = File.join(work, "src", version.id)
      FileUtils.mkdir_p(File.dirname(version.root))
      git(@root, "-c", "core.hooksPath=/dev/null", "worktree", "add", "--quiet", "--detach", version.root, version.tag)
      version.source = @docs_path.empty? ? version.root : File.join(version.root, @docs_path)
      copy_overlay(version)
    end

    def copy_overlay(version)
      version.overlay.each do |path|
        from = File.join(docs, path)
        raise Error, "versions.overlay lists #{path}, which is not in #{docs}" unless File.exist?(from)

        to = File.join(version.source, path)
        FileUtils.rm_rf(to)
        FileUtils.mkdir_p(File.dirname(to))
        FileUtils.cp_r(from, to)
      end
    end

    def build_version(version, versions)
      say("Building #{version.title} (#{version.tag || 'this checkout'}) at #{version.path}")
      run_hook("before_build", version)
      rdoc(version.source, version.output, version_data(version, versions))
      run_hook("after_build", version)
    end

    # What the generator needs to know about the version it documents, passed
    # in RDOCPRESS_VERSION: its kind and label, the stable docs for the
    # banner, and every version for the version selector, with addresses
    # relative to this version's root.
    def version_data(version, versions)
      stable = versions.first
      {
        "id" => version.id, "kind" => version.kind, "title" => version.title, "label" => version.label,
        "release" => release_number(version.tag || stable.tag), "ref" => version.tag || "HEAD",
        "branch" => branch_name, "path" => version.path,
        "stable" => { "title" => stable.title, "url" => relative_version_url(version, stable) },
        "items" => versions.map do |item|
          { "id" => item.id, "title" => item.title, "url" => relative_version_url(version, item) }
        end + extra_items(version)
      }
    end

    # The address of +target+'s root from +version+'s root: ../ from /next/
    # to the stable docs, next/ the other way.
    def relative_version_url(version, target)
      from = version.path.split("/").reject(&:empty?)
      to = target.path.split("/").reject(&:empty?)
      common = from.zip(to).take_while { |a, b| a == b }.length
      url = ("../" * (from.length - common)) + to.drop(common).map { |part| "#{part}/" }.join
      url.empty? ? "./" : url
    end

    def release_number(tag)
      tag.to_s[/\d+\.\d+\.\d+\z/]
    end

    # The versions setting's own items: links such as a changelog, and
    # versions built some other way, such as a frozen /v1/, whose address
    # from the site root becomes relative to +version+'s root.
    def extra_items(version)
      Array(@config.dig("versions", "items")).filter_map do |item|
        next unless item.is_a?(Hash) && item["url"]
        next item if item["external"] || item["url"].to_s.include?("://") || !item["url"].to_s.start_with?("/")

        item.merge("url" => relative_version_url(version, Version.new(path: normalize_path(item["url"]))))
      end
    end

    # Runs rdoc in +source+ into +output+, with the current bundle, so the
    # rdocpress being run documents every version.
    def rdoc(source, output, version)
      env = { "BUNDLE_GEMFILE" => gemfile }
      env["RDOCPRESS_VERSION"] = JSON.generate(version) if version
      files = @rdoc_args.empty? ? Array(@config.dig("build", "files")).map(&:to_s) : @rdoc_args
      command = gemfile ? %w[bundle exec rdoc] : %w[rdoc]
      env.delete("BUNDLE_GEMFILE") unless gemfile
      run!([*command, "--quiet", "--format", "rdocpress", "--op", output, *files], chdir: source, env: env)
    end

    # -- Assembling -------------------------------------------------------

    def assemble(versions)
      guard_destination!
      FileUtils.rm_rf(destination)
      FileUtils.mkdir_p(destination)
      stable, *others = versions
      FileUtils.cp_r(File.join(stable.output, "."), destination)
      others.each do |version|
        target = File.join(destination, version.path)
        FileUtils.rm_rf(target)
        FileUtils.mkdir_p(target)
        FileUtils.cp_r(File.join(version.output, "."), target)
      end
      others.select(&:redirect_missing).each { |version| write_redirects(version) }
      list_sitemaps(others)
      run_hook("after_assemble", stable)
    end

    # Addresses that only exist in a kept version, such as pages removed
    # since 1.x, redirect into that version instead of returning 404.
    def write_redirects(version)
      Dir.glob("**/*.html", base: version.output).each do |relative|
        next if relative == "404.html" || File.exist?(File.join(destination, relative))

        depth = relative.count("/")
        target = ("../" * depth) + version.path.delete_prefix("/") + relative.delete_suffix("index.html")
        path = File.join(destination, relative)
        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, redirect_html(target, "#{baseurl}#{version.path}#{relative.delete_suffix('index.html')}"))
      end
    end

    def redirect_html(target, canonical_path)
      escaped = CGI.escapeHTML(target)
      canonical = @site_url.empty? ? "" : %(\n  <link rel="canonical" href="#{CGI.escapeHTML(@site_url + canonical_path)}">)
      <<~HTML
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <title>Redirecting</title>#{canonical}
          <meta name="robots" content="noindex,follow">
          <script>window.location.replace(#{JSON.generate(target)} + window.location.search + window.location.hash);</script>
          <meta http-equiv="refresh" content="0;url=#{escaped}">
        </head>
        <body><p>This page has moved to <a href="#{escaped}">#{escaped}</a>.</p></body>
        </html>
      HTML
    end

    # robots.txt lists the stable sitemap; the other versions' sitemaps join
    # it when they list a page, which they do only with seo.index_versions.
    def list_sitemaps(versions)
      robots = File.join(destination, "robots.txt")
      return unless File.file?(robots) && File.read(robots).match?(/^Sitemap:/)

      lines = versions.filter_map do |version|
        sitemap = File.join(version.output, "sitemap.xml")
        next unless File.file?(sitemap) && File.read(sitemap).include?("<loc>")

        "Sitemap: #{@site_url}#{baseurl}#{version.path}sitemap.xml"
      end
      File.open(robots, "a") { |file| lines.each { |line| file.puts(line) } } unless lines.empty?
    end

    def guard_destination!
      protected = [docs, @root, Dir.home, "/"].compact.map { |path| File.expand_path(path) }
      return unless protected.include?(destination)

      raise Error, "Refusing to replace #{destination} with the built site; pass a separate --destination"
    end

    # -- Serving ----------------------------------------------------------

    # Documents the checkout again when a file in it changes: rdoc has no
    # watch mode, so this polls modification times once a second.
    def watch(version, versions, work)
      output = File.join(destination, version.path)
      data = versions && version_data(version, versions)
      say("Rebuilding #{version.path} when #{docs} changes")
      Thread.new do
        last = snapshot
        loop do
          sleep 1
          current = snapshot
          next if current == last

          last = current
          begin
            fresh = File.join(work, "watch")
            FileUtils.rm_rf(fresh)
            rdoc(docs, fresh, data)
            FileUtils.rm_rf(output) unless version.path == "/"
            FileUtils.mkdir_p(output)
            FileUtils.cp_r(File.join(fresh, "."), output)
            say("Rebuilt #{version.path}")
          rescue Error => e
            say(e.message)
          end
        end
      end
    end

    def snapshot
      ignored = [destination, File.join(docs, ".git")]
      Dir.glob("**/*", File::FNM_DOTMATCH, base: docs).filter_map do |relative|
        path = File.join(docs, relative)
        next if ignored.any? { |dir| path.start_with?("#{dir}/") || path == dir } || !File.file?(path)

        [relative, File.mtime(path).to_f]
      end.sort.hash
    end

    def serve_directory(host, port)
      require "webrick"
      server = WEBrick::HTTPServer.new(BindAddress: host, Port: port, AccessLog: [], Logger: WEBrick::Log.new(File::NULL))
      server.mount(baseurl.empty? ? "/" : baseurl, WEBrick::HTTPServlet::FileHandler, destination)
      %w[INT TERM].each { |signal| trap(signal) { server.shutdown } }
      say("Serving http://#{host}:#{port}#{baseurl}/")
      server.start
    end

    # -- Hooks ------------------------------------------------------------

    # build.before_build, after_build and after_assemble: shell commands run
    # from the docs folder, with the version's details in the environment,
    # under rdocpress's names and Jekyll VitePress's.
    def run_hook(name, version)
      Array(hooks[name]).each do |command|
        say("Running #{name} for #{version.id}: #{command}")
        with_original_env { run!(["sh", "-c", command.to_s], chdir: docs, env: hook_env(version)) }
      end
    end

    def hook_env(version)
      values = {
        "DOCS" => docs, "SITE" => destination,
        "VERSION_ID" => version.id, "VERSION_KIND" => version.kind, "VERSION_REF" => version.tag || "HEAD",
        "VERSION_SOURCE" => version.source, "VERSION_ROOT" => version.root,
        "VERSION_OUTPUT" => version.output || destination,
        "VERSION_BASEURL" => "#{baseurl}#{version.path.to_s.chomp('/')}",
        "VERSION_URL" => "#{@site_url}#{baseurl}#{version.path || '/'}"
      }
      values.each_with_object({}) do |(key, value), env|
        env["RDOCPRESS_#{key}"] = value.to_s
        env["VITEPRESS_#{key}"] = value.to_s
      end
    end

    # -- Helpers ----------------------------------------------------------

    def default_destination
      options = File.join(@docs, ".rdoc_options")
      op_dir = File.file?(options) ? (YAML.safe_load_file(options, permitted_classes: [Symbol]) rescue nil)&.dig("op_dir") : nil
      op_dir || "_site"
    end

    def gemfile
      return ENV["BUNDLE_GEMFILE"] if ENV["BUNDLE_GEMFILE"] && !ENV["BUNDLE_GEMFILE"].empty?

      path = File.join(docs, "Gemfile")
      File.file?(path) ? path : nil
    end

    def with_original_env(&)
      defined?(Bundler) ? Bundler.with_original_env(&) : yield
    end

    def remove_worktree(version)
      return unless version.tag && version.root && File.directory?(version.root)

      git(@root, "worktree", "remove", "--force", version.root, allow_failure: true)
    end

    def relative_docs_path
      real_root = File.realpath(@root)
      real_docs = File.realpath(docs)
      real_docs == real_root ? "" : real_docs.delete_prefix("#{real_root}/")
    end

    def display_docs_path
      @docs_path.empty? ? "the repository root" : @docs_path
    end

    def branch_name
      @branch_name ||= begin
        name = git(@root, "rev-parse", "--abbrev-ref", "HEAD", allow_failure: true).to_s.strip
        name = ENV["GITHUB_REF_NAME"].to_s if (name.empty? || name == "HEAD") && ENV["GITHUB_REF_TYPE"] == "branch"
        name.empty? || name == "HEAD" ? "main" : name
      end
    end

    def title_for(template, version, default)
      template ? template.to_s.gsub(":version", version) : default
    end

    def setting_hash(value)
      value.is_a?(Hash) ? value : {}
    end

    def normalize_path(value)
      path = "/#{value.to_s.strip.delete_prefix('/')}"
      path.end_with?("/") ? path : "#{path}/"
    end

    def normalize_baseurl(value)
      value = value.to_s.strip
      return "" if value.empty? || value == "/"

      "/#{value.delete_prefix('/')}".sub(%r{/+\z}, "")
    end

    def single(reason)
      say("Building one version of the docs: #{reason}.")
      nil
    end

    def say(message)
      @out.puts("rdocpress: #{message}")
      nil
    end

    def git(dir, *args, allow_failure: false)
      output, status = Open3.capture2e("git", "-C", dir, *args)
      return output if status.success?
      return nil if allow_failure

      raise Error, "git #{args.join(' ')} failed:\n#{output}"
    end

    def run!(command, chdir:, env: {})
      success = system(env, *command, chdir: chdir)
      raise Error, "#{command.first(4).join(' ')} ... failed" unless success
    end
  end
end
