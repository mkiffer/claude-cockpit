//! Where the state hook's files live. The code that performs the actions joins it next.

use std::path::{Path, PathBuf};

/// Where things live under $HOME. The names match claude/hooks/lib/claude-lib.sh.
pub struct Dirs {
    status: PathBuf,
}

impl Dirs {
    pub fn under_home(home: &Path) -> Dirs {
        Dirs {
            status: home.join(".claude/status"),
        }
    }

    pub fn label_marker(&self, session_id: &str) -> PathBuf {
        self.markers().join(format!("label-{session_id}"))
    }

    fn markers(&self) -> PathBuf {
        self.status.join("markers")
    }
}
