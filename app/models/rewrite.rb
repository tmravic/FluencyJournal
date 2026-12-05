class Rewrite < Journal
  # Entry forms and links use journal routes. The subclass name would
  # look up rewrite_entries_path, which is not a route.
  def self.model_name
    Journal.model_name
  end
end
