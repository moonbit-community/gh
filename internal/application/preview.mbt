///|
async fn Application::preview(
  self : Application,
  args : @cli.Arguments,
) -> Unit {
  let prompts = match args.value("prompt") {
    Some(name) => [name]
    None =>
      [
        "select", "multi-select", "multi-select-with-search", "input", "password",
        "confirm", "auth-token", "confirm-deletion", "input-hostname", "markdown-editor",
      ]
  }
  for name in prompts {
    let (title, question) = match name {
      "select" =>
        (
          "Single Select", "Favorite cuisine? [Italian, Greek, Indian, Japanese, American]",
        )
      "multi-select" => ("Multi Select", "Favorite cuisines? (comma separated)")
      "multi-select-with-search" =>
        ("Multi Select With Search", "Select an option (comma separated)")
      "input" => ("Text Input", "Favorite meal? (Breakfast)")
      "confirm" => ("Confirmation", "Are you sure? (Y/n)")
      "confirm-deletion" =>
        ("Deletion Confirmation", "Type delete-me to confirm deletion")
      "input-hostname" => ("Hostname", "Hostname:")
      "password" | "auth-token" =>
        ("Masked input", "Enter a sample value in the editor")
      "markdown-editor" => ("Markdown Editor", "Edit your text:")
      _ =>
        raise Diagnostic(
          "unknown prompter type: " + Json::string(name).stringify(),
        )
    }
    self.io.print("Demonstrating " + title + "\n")
    (self.io.stderr)("? " + question + " ")
    if name is ("markdown-editor" | "password" | "auth-token") {
      let editor = (self.io.env)("GH_EDITOR").unwrap_or(
        self.config.settings(None)["editor"],
      )
      guard !editor.is_empty() else {
        raise Failure("set GH_EDITOR for editor prompts")
      }
      let value = (self.io.edit)(
        editor,
        if name == "markdown-editor" {
          "default text value"
        } else {
          ""
        },
      )
      if name == "markdown-editor" {
        self.io.print("Returned text: " + value + "\n")
      } else {
        self.io.print("Input received\n")
      }
      continue
    }
    guard (self.io.read_line)() is Some(line) else {
      raise Diagnostic("could not prompt: EOF")
    }
    let result = match name {
      "select" =>
        "Favorite cuisine: " + (if line.is_empty() { "Italian" } else { line })
      "multi-select" =>
        line
        .split(",")
        .map(x => "Favorite cuisine: " + x.trim().to_owned())
        .collect()
        .join("\n")
      "multi-select-with-search" => "Selected options: " + line
      "confirm" =>
        "Confirmation: " + (line.to_lower() is ("" | "y" | "yes")).to_string()
      "confirm-deletion" =>
        if line == "delete-me" {
          "Item deleted"
        } else {
          raise Diagnostic("deletion not confirmed")
        }
      "input-hostname" => "Hostname: " + @github.hostname(line)
      _ => "You typed: " + (if line.is_empty() { "Breakfast" } else { line })
    }
    self.io.print(result + "\n")
  }
}
