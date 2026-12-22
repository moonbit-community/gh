///|
fn cache_duration(value : String) -> UInt64 raise {
  guard value =~ (
    re"^" +
    (re"[0-9]+" as amount) +
    (re"(ms|s|m|h)" as unit) +
    re"$"
  ) else {
    raise Failure("expected a cache duration such as 60s, 5m or 1h")
  }
  let n = @cli.positive(amount.to_owned(), "cache duration")
  n.to_uint64() *
  (match unit {
    "h" => 3600000UL
    "m" => 60000UL
    "s" => 1000UL
    _ => 1UL
  })
}
