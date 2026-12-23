///|
/// Only construct SGR parameters from known flags and palette indices.
/// A style argument can itself come from untrusted JSON.
pub fn styled_text(style : String, text : String) -> String {
  let codes = ["0"]
  let (fg, bg) = style.split_once(":").unwrap_or((style[:], ""))
  for i, color in [fg, bg] {
    if i == 1 && color.is_empty() {
      break
    }
    let (name, flags) = color.split_once("+").unwrap_or((color, ""))
    if i == 0 {
      for
        (flag, code) in [
          ('b', "1"),
          ('d', "2"),
          ('u', "4"),
          ('i', "7"),
          ('s', "9"),
        ] {
        if flags.contains_char(flag) {
          codes.push(code)
        }
      }
    }
    let base = if i == 0 { 30 } else { 40 }
    if name =~ re"^[0-9]{1,3}$" &&
      (@string.parse_int(name) catch { _ => 256 }) < 256 {
      codes.push((base + 8).to_string() + ";5;" + name.to_owned())
    } else {
      let index = match name {
        "red" => 1
        "green" => 2
        "yellow" => 3
        "blue" => 4
        "magenta" => 5
        "cyan" => 6
        "white" => 7
        "default" => 9
        _ => 0
      }
      codes.push(
        (base + index + (if flags.contains_char('h') { 60 } else { 0 })).to_string(),
      )
    }
  }
  "\u001b[" + codes.join(";") + "m" + text + "\u001b[0m"
}
