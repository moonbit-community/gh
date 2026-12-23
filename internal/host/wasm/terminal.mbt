///|
/// Use only the sidecar bundled with the pinned tty dependency. In particular,
/// never deliver secret keystrokes to a path supplied by the environment.
async fn open_terminal() -> @tty.Tty? {
  if !@env.get_env_var("TTY_SIDECAR").unwrap_or("").is_empty() {
    return None
  }
  Some(@tty.Tty::open()) catch {
    _ => None
  }
}

///|
fn cancelled(event : @tty.Event) -> Bool {
  match event {
    Input(Key({ code: Escape, .. })) => true
    Input(Key({ code: Char('c' | 'd'), modifiers, .. })) => modifiers.ctrl()
    _ => false
  }
}

///|
pub async fn read_secret(question : String) -> String? {
  guard open_terminal() is Some(tty) else {
    raise Failure(
      "hidden input unavailable, use gh auth login --with-token on stdin",
    )
  }
  defer tty.close()
  tty.with_raw_mode(() => {
    tty.with_bracketed_paste(() => {
      tty.write("? " + question + " ")
      defer @async.protect_from_cancel(() => tty.write("\r\n"))
      let chars = []
      for ;; {
        let event = tty.read_event()
        if cancelled(event) {
          return None
        }
        match event {
          Input(Key({ kind: Release, .. })) => continue
          Input(Key({ code: Enter | KeypadEnter, .. })) =>
            return Some(String::from_array(chars))
          Input(Key({ code: Backspace | Delete, .. })) => ignore(chars.pop())
          Input(Key({ code: Char('u'), modifiers, .. })) if modifiers.ctrl() =>
            chars.clear()
          Input(Key({ code: Char(c), modifiers, .. })) if !modifiers.ctrl() =>
            chars.push(c)
          Input(Paste(text)) => chars.append(text.trim().iter().collect())
          _ => ()
        }
      }
    })
  })
}

///|
async fn clear_rows(tty : @tty.Tty, rows : Int32) -> Unit {
  for i in 0..<rows {
    tty.write("\r")
    tty.erase_line_all()
    if i + 1 < rows {
      tty.cursor_up(1)
    }
  }
}

///|
pub async fn menu(
  question : String,
  choices : Array[String],
) -> @host.Selection {
  guard open_terminal() is Some(tty) else { return Unavailable }
  defer tty.close()
  tty.with_raw_mode(() => {
    tty.disable_auto_wrap()
    defer @async.protect_from_cancel(() => tty.enable_auto_wrap())
    tty.hide_cursor()
    defer @async.protect_from_cancel(() => tty.show_cursor())
    let filter : Array[Char] = []
    let mut selected = 0
    let mut drawn = 0
    defer @async.protect_from_cancel(() => clear_rows(tty, drawn))
    for ;; {
      let query = String::from_array(filter)
      let term = query.to_lower()
      let matches = []
      for i, label in choices {
        if query.is_empty() ||
          label.to_lower().contains(term) ||
          query == (i + 1).to_string() {
          matches.push(i)
        }
      }
      let height = (tty.window_size().rows - 2).max(1).min(8)
      selected = selected.min(matches.length() - 1).max(0)
      let start = (selected - height + 1).max(0)
      let end = (start + height).min(matches.length())
      clear_rows(tty, drawn)
      tty.write(
        "? " +
        question +
        "  " +
        (if query.is_empty() {
          "[↑↓ to move, type to filter]"
        } else {
          query
        }),
      )
      drawn = 1
      for i in start..<end {
        tty.write(
          (if i == selected { "\r\n> " } else { "\r\n  " }) +
          choices[matches[i]],
        )
        drawn += 1
      }
      if matches.is_empty() {
        tty.write("\r\n  No matches")
        drawn += 1
      }
      let event = tty.read_event()
      if cancelled(event) {
        return Cancelled
      }
      match event {
        Input(Key({ kind: Release, .. })) => continue
        Input(Key({ code: Up, .. })) =>
          selected = if selected == 0 {
            matches.length() - 1
          } else {
            selected - 1
          }
        Input(Key({ code: Down | Tab, .. })) =>
          selected = if selected + 1 >= matches.length() {
            0
          } else {
            selected + 1
          }
        Input(Key({ code: Home, .. })) => selected = 0
        Input(Key({ code: End, .. })) => selected = matches.length() - 1
        Input(Key({ code: Enter | KeypadEnter, .. })) if matches.get(selected)
          is Some(index) => {
          clear_rows(tty, drawn)
          drawn = 0
          tty.write("? " + question + " " + choices[index] + "\r\n")
          return Selected(index)
        }
        Input(Key({ code: Backspace | Delete, .. })) => {
          ignore(filter.pop())
          selected = 0
        }
        Input(Key({ code: Char(c), modifiers, .. })) if !modifiers.ctrl() &&
          c.to_int() >= 32 => {
          filter.push(c)
          selected = 0
        }
        _ => ()
      }
    }
  })
}
