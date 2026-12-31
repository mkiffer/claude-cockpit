//create the rust trait that handles tmux and zellij.

#[derive(Debug, PartialEq, Clone)]
pub struct PaneId(String);

#[derive(Debug, PartialEq, Clone)]
pub struct WindowId(String);

/// Every way `list_panes` can fail. "Timed out" and "tmux failed" join in step 3.
#[derive(Debug, PartialEq, Clone)]
pub enum MultiplexerError {
    /// A row with the wrong number of fields. Holds the row, to show what arrived.
    BadRow(String),
}

#[derive(Debug, PartialEq, Clone)]
pub struct Pane {
    pub pane_id: PaneId,
    pub window_id: WindowId,
    pub window_name: String,
    pub command: String,
    pub cwd: String,
    pub is_on_screen: bool,
    pub role: Option<String>,
}

pub trait Multiplexer {
    fn current_pane(&self) -> Option<PaneId>;
    fn list_panes(&self) -> Result<Vec<Pane>, MultiplexerError>;
}

// pub struct Tmux{
//     path: PathBuf,
//     pane_list: Vec<Pane>,
// }
//
// impl Multiplexer for Tmux{
//     fn current_pane(&self){
//         match pane_id {
//             Ok() -> //get pane id
//             _ -> // return error?
//         }
//     }
// }

/// Reads the output of `tmux list-panes -a -F ...`, one pane per line. Not part of the
/// trait: the row format belongs to tmux, and Zellij will need its own parser.
fn parse_panes(output: &str) -> Result<Vec<Pane>, MultiplexerError> {
    // 1. Go through output.lines().
    let rows = output.lines();

    // 2. Turn each line into a Result<Pane, _> with parse_row (map).
    rows.map(parse_row).collect()
    // 3. collect() them. The return type makes it one Result, stopping at the first error.
}

/// One row: nine fields with a tab between them, the role last.
///
///   pane_id  window_id  pane_active  window_active  session_attached
///   command  window_name  cwd  role
fn parse_row(row: &str) -> Result<Pane, MultiplexerError> {
    // 1. Split on '\t' and collect into a Vec<&str>.
    let fields: Vec<&str> = row.split('\t').collect();
    // 2. Name the nine fields, or return BadRow:
    //        let [pane_id, window_id, ...] = fields.as_slice() else { return Err(...) };
    let &[
        pane_id,
        window_id,
        pane_active,
        window_active,
        session_attached,
        command,
        window_name,
        cwd,
        role,
    ] = fields.as_slice()
    else {
        return Err(MultiplexerError::BadRow(row.to_string()));
    };
    // 3. Work out is_on_screen: both flags are "1", and session_attached is above zero.
    //    It counts clients, so it can be 2 or more. Decide what a non-number means.

    let Ok(num_of_sessions) = session_attached.parse::<u32>() else {
        return Err(MultiplexerError::BadRow(row.to_string()));
    };

    let is_on_screen = window_active == "1" && pane_active == "1" && num_of_sessions > 0;

    // 4. Work out role: "" becomes None, anything else Some.

    let role = match role {
        "" => None,
        role => Some(role.to_string()),
    };

    // 5. Build the Pane. The fields are &str and Pane owns Strings, so convert each one.
    Ok(Pane {
        pane_id: PaneId(pane_id.to_string()),
        window_id: WindowId(window_id.to_string()),
        window_name: window_name.to_string(),
        command: command.to_string(),
        cwd: cwd.to_string(),
        is_on_screen,
        role,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_full_row_becomes_a_pane() {
        let output = "%7\t@1\t1\t1\t1\tbash\tclaude-cockpit\t/Users/mk/projects\teditor\n";
        let expected = Pane {
            pane_id: PaneId("%7".to_string()),
            window_id: WindowId("@1".to_string()),
            window_name: "claude-cockpit".to_string(),
            command: "bash".to_string(),
            cwd: "/Users/mk/projects".to_string(),
            is_on_screen: true,
            role: Some("editor".to_string()),
        };
        assert_eq!(parse_panes(output), Ok(vec![expected]));
    }

    #[test]
    fn an_empty_window_name_does_not_move_the_later_fields() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\t\t/Users/mk\teditor\n").unwrap();
        assert_eq!(panes[0].window_name, "");
        assert_eq!(panes[0].cwd, "/Users/mk");
        assert_eq!(panes[0].role, Some("editor".to_string()));
    }

    #[test]
    fn an_unset_role_is_none() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\tmain\t/Users/mk\t\n").unwrap();
        assert_eq!(panes[0].role, None);
    }

    #[test]
    fn a_cwd_with_a_space_is_kept_whole() {
        let panes = parse_panes("%7\t@1\t1\t1\t1\tbash\tmain\t/Users/mk/my notes\t\n").unwrap();
        assert_eq!(panes[0].cwd, "/Users/mk/my notes");
    }

    /// Without a UTF-8 locale tmux writes every tab as `_`. The good row before it must
    /// not hide the error.
    #[test]
    fn a_row_spoiled_by_the_locale_is_an_error() {
        let good = row("1", "1", "1");
        let spoiled = "%0_@0_1_0_1_bash_main_/Users/mk_";
        assert_eq!(
            parse_panes(&format!("{good}\n{spoiled}\n")),
            Err(MultiplexerError::BadRow(spoiled.to_string()))
        );
    }

    #[test]
    fn a_client_count_that_is_not_a_number_is_an_error() {
        let bad = row("1", "1", "many");
        assert_eq!(parse_panes(&bad), Err(MultiplexerError::BadRow(bad)));
    }

    #[test]
    fn no_output_is_no_panes() {
        assert_eq!(parse_panes(""), Ok(vec![]));
    }

    #[test]
    fn on_screen_needs_an_active_pane_an_active_window_and_a_client() {
        let is_on_screen = |row: String| parse_panes(&row).unwrap()[0].is_on_screen;
        assert!(is_on_screen(row("1", "1", "1")));
        assert!(is_on_screen(row("1", "1", "2")), "two clients attached");
        assert!(!is_on_screen(row("0", "1", "1")), "another pane is active");
        assert!(
            !is_on_screen(row("1", "0", "1")),
            "another window is active"
        );
        assert!(!is_on_screen(row("1", "1", "0")), "no client attached");
    }

    /// A good row, apart from the three fields that decide is_on_screen.
    fn row(pane_active: &str, window_active: &str, session_attached: &str) -> String {
        format!(
            "%7\t@1\t{pane_active}\t{window_active}\t{session_attached}\tbash\tmain\t/Users/mk\t"
        )
    }
}
