///|
async fn Application::can_prompt(self : Application) -> Bool {
  (self.io.env)("GH_PROMPT_DISABLED").unwrap_or("").is_empty() &&
  (self.io.terminal)(0) &&
  (self.io.terminal)(1) &&
  self.config.settings(None)["prompt"] != "disabled"
}

///|
async fn Application::prompt(self : Application, question : String) -> String {
  (self.io.stderr)("? " + question + " ")
  guard (self.io.read_line)() is Some(line) else {
    raise Diagnostic("could not prompt: EOF")
  }
  line.trim().to_owned()
}

///|
async fn Application::choose(
  self : Application,
  question : String,
  choices : Array[String],
) -> Int32 {
  guard !choices.is_empty() else { raise Failure("no choices available") }
  if (self.io.env)("GH_ACCESSIBLE_PROMPTER").unwrap_or("").is_empty() &&
    (self.io.env)("TERM") != Some("dumb") &&
    self.config.settings(None)["accessible_prompter"] != "enabled" {
    match (self.io.menu)(question, choices.map(clean)) {
      Selected(i) => return i
      Cancelled => raise Exit(2)
      Unavailable => ()
    }
  }
  for i, label in choices {
    (self.io.stderr)("\{i + 1}. " + clean(label) + "\n")
  }
  for ;; {
    let answer = self.prompt(question)
    if answer.is_empty() {
      return 0
    }
    for i, choice in choices {
      if answer == (i + 1).to_string() || answer.equal_ignore_ascii_case(choice) {
        return i
      }
    }
    (self.io.stderr)("Please select an option from 1 to \{choices.length()}.\n")
  }
}

///|
async fn Context::confirm_deletion(self : Context) -> Unit {
  if self.args.flag("yes") {
    return
  }
  guard self.app.can_prompt() else {
    raise Failure("confirm deletion with --yes")
  }
  if !self.app.confirm("Delete this comment?", default=false) {
    raise Exit(2)
  }
}

///|
async fn Application::confirm(
  self : Application,
  question : String,
  default~ : Bool,
) -> Bool {
  let choices = if default { " (Y/n)" } else { " (y/N)" }
  for ;; {
    match self.prompt(question + choices).to_lower() {
      "y" | "yes" => return true
      "n" | "no" => return false
      "" => return default
      _ => continue
    }
  }
}
