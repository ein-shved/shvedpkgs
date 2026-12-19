use serde::{Deserialize, Serialize};
use serde_yaml::Value;
use std::collections::BTreeMap;
use std::env;
use std::fs::{self, File, Permissions};
use std::io::ErrorKind;
use std::os::unix::fs::PermissionsExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use tempfile::NamedTempFile;

type Result<T> = std::result::Result<T, &'static str>;

#[derive(Default, Deserialize, Serialize)]
struct Database {
    users: BTreeMap<String, User>,
}

#[derive(Deserialize, Serialize)]
struct User {
    displayname: String,
    #[serde(default)]
    email: String,
    #[serde(default)]
    groups: Vec<String>,
    #[serde(default)]
    disabled: bool,
    #[serde(default)]
    password: String,
}

fn read_manifest(path: &Path) -> Result<Database> {
    let file = File::open(path).map_err(|_| "cannot read the Nix manifest")?;
    serde_json::from_reader(file).map_err(|_| "invalid Nix manifest")
}

fn read_database(path: &Path) -> Result<Database> {
    match fs::symlink_metadata(path) {
        Err(error) if error.kind() == ErrorKind::NotFound => {
            return Ok(Database::default());
        }
        Err(_) => return Err("cannot access the existing database"),
        Ok(_) => {}
    }
    if !path.is_file() {
        return Err("the existing database is not a regular file");
    }

    let file =
        File::open(path).map_err(|_| "cannot read the existing database")?;
    // Value deserialization rejects non-string password scalars.
    let document: Value = serde_yaml::from_reader(file)
        .map_err(|_| "cannot parse the existing database")?;
    let database: Database = serde_yaml::from_value(document)
        .map_err(|_| "invalid existing database")?;
    if database.users.values().any(|user| user.password.is_empty()) {
        return Err("an existing account has no password hash");
    }
    Ok(database)
}

fn initial_password() -> Result<String> {
    // Both output streams may contain secrets; never include them in errors.
    let output = Command::new("authelia")
        .args(["crypto", "hash", "generate", "argon2", "--random"])
        .output()
        .map_err(|_| "cannot run the native password hash command")?;
    if !output.status.success() {
        return Err("the native password hash command failed");
    }
    let text = std::str::from_utf8(&output.stdout)
        .map_err(|_| "invalid native password hash output")?;
    text.lines()
        .find_map(|line| line.strip_prefix("Digest: "))
        .filter(|digest| !digest.is_empty())
        .map(str::to_owned)
        .ok_or("the native CLI returned no password hash")
}

fn write_database(path: &Path, database: &Database) -> Result<()> {
    let directory = path
        .parent()
        .filter(|parent| !parent.as_os_str().is_empty())
        .unwrap_or_else(|| Path::new("."));
    let mut temporary = NamedTempFile::new_in(directory)
        .map_err(|_| "cannot create a private temporary database")?;
    temporary
        .as_file()
        .set_permissions(Permissions::from_mode(0o600))
        .map_err(|_| "cannot set database permissions")?;
    serde_yaml::to_writer(&mut temporary, database)
        .map_err(|_| "cannot serialize the synchronized database")?;
    temporary
        .as_file()
        .sync_all()
        .map_err(|_| "cannot write the synchronized database")?;
    temporary
        .persist(path)
        .map_err(|_| "cannot replace the native database")?;
    Ok(())
}

fn main() -> Result<()> {
    let paths: Vec<PathBuf> =
        env::args_os().skip(1).map(PathBuf::from).collect();
    let [manifest, path] = paths.as_slice() else {
        return Err("expected manifest and database paths");
    };
    let mut database = read_manifest(manifest)?;
    let mut previous = read_database(path)?;
    for (login, user) in &mut database.users {
        user.password = match previous.users.remove(login) {
            Some(previous_user) => previous_user.password,
            None => initial_password()?,
        };
    }
    write_database(path, &database)
}
