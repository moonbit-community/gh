///|
async fn Context::ssh_public_key(self : Context, path : String) -> String {
  let key = @utf8.decode((self.app.io.read)(path)).trim().to_owned()
  guard !key.contains_any(chars="\n\r") &&
    (
      key.has_prefix("ssh-") ||
      key.has_prefix("ecdsa-") ||
      key.has_prefix("sk-")
    ) else {
    raise Failure("expected an SSH public key")
  }
  key
}

///|
async fn Context::keys(self : Context, action : String) -> Unit {
  let args = self.args
  let gpg = args.command is GpgKey
  let endpoint = if gpg {
    "user/gpg_keys"
  } else {
    match args.value("type").unwrap_or("authentication") {
      "authentication" => "user/keys"
      "signing" => "user/ssh_signing_keys"
      _ => raise Failure("expected authentication or signing")
    }
  }
  match action {
    "list" => {
      let rows = @ops.collect(
        self.client,
        @http.Request::get(endpoint),
        @int.MAX_VALUE,
      )
      let keys = if gpg {
        ["key_id", "id", "created_at"]
      } else {
        ["title", "key", "id"]
      }
      self.show(Json::array(rows), row => {
        columns([ for key in keys => @ops.text(row, key) ])
      })
    }
    "add" => {
      let path = args.value("file").unwrap_or("-")
      let fields : Map[String, Json] = Map([])
      if gpg {
        let key = @utf8.decode((self.app.io.read)(path)).trim().to_owned()
        guard key.has_prefix("-----BEGIN PGP PUBLIC KEY BLOCK-----") &&
          !key.contains("PRIVATE KEY") else {
          raise Failure("expected an armored GPG public key")
        }
        fields["armored_public_key"] = Json::string(key)
      } else {
        fields["key"] = Json::string(self.ssh_public_key(path))
      }
      copy_strings(args, fields, [("title", "title")])
      ignore(
        self.client.request(
          @http.Request::post(endpoint).body_json(Json::object(fields)),
        ),
      )
    }
    _ => {
      let key = args.required("id")
      let id = if gpg {
        let rows = @ops.collect(
          self.client,
          @http.Request::get(endpoint),
          @int.MAX_VALUE,
        )
        guard rows.iter().find_first(row => @ops.text(row, "key_id") == key)
          is Some(row) else {
          raise Failure(
            "unable to delete GPG key " +
            key +
            ": either the GPG key is not found or it is not owned by you",
          )
        }
        @ops.text(row, "id")
      } else {
        key
      }
      guard id =~ re"^[0-9]+$" else {
        raise Failure("expected a numeric key ID")
      }
      ignore(self.client.request(@http.Request::delete(endpoint + "/" + id)))
    }
  }
}
