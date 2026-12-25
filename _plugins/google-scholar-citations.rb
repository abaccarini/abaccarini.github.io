require "active_support/all"
require 'json'
require 'nokogiri'
require 'open-uri'

module Helpers
  extend ActiveSupport::NumberHelper
end

module Jekyll
  class GoogleScholarCitationsTag < Liquid::Tag
    Citations = { }

    # Google blocks most builds, so each build publishes its counts to this file. If a fetch fails,
    # reuse the last good count: from the live site, else from the copy in the repo.
    STORE = "assets/json/scholar_citations.json"

    def self.last_good(site)
      live_url = "#{site.config['url']}#{site.config['baseurl']}/#{STORE}"
      @last_good ||= [site.in_source_dir(STORE), live_url].map do |source|
        JSON.parse(URI.open(source).read)
      rescue StandardError => e
        puts "No stored citation counts at #{source}: #{e.message}"
        {}
      end.reduce(:merge)
    end

    def initialize(tag_name, params, tokens)
      super
      splitted = params.split(" ").map(&:strip)
      @scholar_id = splitted[0]
      @article_id = splitted[1]
    end

    def render(context)
      article_id = context[@article_id.strip]
      scholar_id = context[@scholar_id.strip]
      article_url = "https://scholar.google.com/citations?view_op=view_citation&hl=en&user=#{scholar_id}&citation_for_view=#{scholar_id}:#{article_id}"

      begin
          # If the citation count has already been fetched, return it
          if GoogleScholarCitationsTag::Citations[article_id]
            return GoogleScholarCitationsTag::Citations[article_id]
          end

          # Sleep for a random amount of time to avoid being blocked
          sleep(rand(1.5..3.5))

          # Fetch the article page
          doc = Nokogiri::HTML(URI.open(article_url, "User-Agent" => "Ruby/#{RUBY_VERSION}"))

          # Google may serve a "Verifying..." page instead; don't count that as 0 citations
          raise "not an article page (#{doc.title})" unless doc.at_css('#gsc_oci_title')

          # Attempt to extract the "Cited by n" string from the meta tags
          citation_count = 0

          # Look for meta tags with "name" attribute set to "description"
          description_meta = doc.css('meta[name="description"]')
          og_description_meta = doc.css('meta[property="og:description"]')

          if !description_meta.empty?
            cited_by_text = description_meta[0]['content']
            matches = cited_by_text.match(/Cited by (\d+[,\d]*)/)

            if matches
              citation_count = matches[1].sub(",", "").to_i
            end

          elsif !og_description_meta.empty?
            cited_by_text = og_description_meta[0]['content']
            matches = cited_by_text.match(/Cited by (\d+[,\d]*)/)

            if matches
              citation_count = matches[1].sub(",", "").to_i
            end
          end

        citation_count = Helpers.number_to_human(citation_count, :format => '%n%u', :precision => 2, :units => { :thousand => 'K', :million => 'M', :billion => 'B' })

      rescue Exception => e
        # Handle any errors that may occur during fetching
        citation_count = GoogleScholarCitationsTag.last_good(context.registers[:site])[article_id] || "N/A"

        # Print the error message including the exception class and message
        puts "Error fetching citation count for #{article_id}, using #{citation_count}: #{e.class} - #{e.message}"
      end


      GoogleScholarCitationsTag::Citations[article_id] = citation_count
      return "#{citation_count}"
    end
  end
end

Jekyll::Hooks.register :site, :post_write do |site|
  tag = Jekyll::GoogleScholarCitationsTag
  counts = tag.last_good(site).merge(tag::Citations.reject { |_, count| count == "N/A" })
  File.write(site.in_dest_dir(tag::STORE), JSON.pretty_generate(counts))
end

Liquid::Template.register_tag('google_scholar_citations', Jekyll::GoogleScholarCitationsTag)
