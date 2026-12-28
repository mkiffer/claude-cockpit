//! The hook's two logs. A hook prints nothing and always exits 0, so this is the only
//! place a failure can be seen. Never log the prompt or the raw JSON.

use std::fs::{self, OpenOptions};
use std::io::{self, Write};
use std::path::Path;

/// A log bigger than this is renamed to `<name>.old`, replacing the previous one.
const MAX_BYTES: u64 = 256 * 1024;

/// Appends one line: the time in epoch seconds, a space, then the message. A log that
/// cannot be written is ignored, because logging must never break the hook.
pub fn append(path: &Path, time_now: u64, message: &str) {
    let _ = try_append(path, time_now, message);
}

fn try_append(path: &Path, time_now: u64, message: &str) -> io::Result<()> {
    rotate_if_large(path)?;
    let line = format!("{time_now} {message}\n");
    // One write for the whole line. Sessions overlap, and with two writes another
    // session's line could land in the middle of this one.
    OpenOptions::new()
        .append(true)
        .create(true)
        .open(path)?
        .write_all(line.as_bytes())
}

/// Renames a log that has passed MAX_BYTES, so the next append starts a new file.
fn rotate_if_large(path: &Path) -> io::Result<()> {
    match fs::metadata(path) {
        Ok(log) if log.len() > MAX_BYTES => fs::rename(path, path.with_added_extension("old")),
        Ok(_) => Ok(()),
        // The first run has no log yet. The append creates it.
        Err(error) if error.kind() == io::ErrorKind::NotFound => Ok(()),
        Err(error) => Err(error),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::path::PathBuf;

    /// An empty directory of this test's own.
    fn temp_dir(test: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("cockpit-log-{}-{test}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    /// Fails if the file is not created, or if the second line replaces the first.
    #[test]
    fn append_creates_the_file_then_adds_to_it() {
        let dir = temp_dir("append");
        let path = dir.join("a.log");
        append(&path, 100, "first");
        append(&path, 101, "second");
        assert_eq!(
            fs::read_to_string(&path).unwrap(),
            "100 first\n101 second\n"
        );
        fs::remove_dir_all(dir).unwrap();
    }

    /// The directory does not exist, so the open fails. Fails if that panics.
    #[test]
    fn append_ignores_a_log_it_cannot_write() {
        let dir = temp_dir("unwritable");
        append(&dir.join("missing/a.log"), 100, "lost");
        assert!(!dir.join("missing").exists());
        fs::remove_dir_all(dir).unwrap();
    }

    /// Over the cap, the old lines move aside. At the cap exactly, nothing moves.
    #[test]
    fn append_moves_a_large_log_aside() {
        let dir = temp_dir("rotate");
        let (path, old) = (dir.join("a.log"), dir.join("a.log.old"));

        fs::write(&path, "x".repeat(MAX_BYTES as usize)).unwrap();
        append(&path, 100, "at the cap");
        assert!(!old.exists(), "moved too early");

        append(&path, 101, "past the cap");
        assert_eq!(fs::read_to_string(&path).unwrap(), "101 past the cap\n");
        assert!(old.exists());
        fs::remove_dir_all(dir).unwrap();
    }
}
