//handle the state of an agents session
use clap::ValueEnum;
use serde_json::Value;

#[derive(Clone, Copy, ValueEnum, Debug, PartialEq)]
pub enum AgentState {
    Idle,
    Running,
    Permission,
    Done,
    Clear,
}

impl AgentState {
    /// The word used in the state file and as the notifier's argument.
    pub fn as_str(self) -> &'static str {
        match self {
            AgentState::Idle => "idle",
            AgentState::Running => "running",
            AgentState::Permission => "permission",
            AgentState::Done => "done",
            AgentState::Clear => "clear",
        }
    }
}

pub struct Payload {
    pub session_id: String,
    pub cwd: String,
    /// What was wrong with the payload, for the log. It never holds the payload's text.
    pub problem: Option<&'static str>,
}

impl Payload {
    /// Reads the two fields the hook needs. Never fails: a session must not be
    /// disturbed by a bad payload, so whatever is missing becomes "unknown" or empty.
    pub fn parse(raw: &str) -> Payload {
        // Bad or empty JSON becomes Null, so both lookups below give None.
        let parsed = serde_json::from_str::<Value>(raw);
        let json_is_bad = parsed.is_err();
        let value = parsed.unwrap_or(Value::Null);

        // The session id becomes a file name, so an unsafe one is no id at all.
        let safe_id = Some(text_or_empty(value.get("session_id"))).filter(|id| is_file_safe(id));

        // Bad JSON has no session id either, so it is checked first: it is the cause.
        let problem = if json_is_bad {
            Some("the payload is not valid JSON")
        } else if safe_id.is_none() {
            Some("the session id is missing or not safe as a file name")
        } else {
            None
        };

        Payload {
            session_id: safe_id.unwrap_or_else(|| "unknown".to_string()),
            cwd: escape_to_one_line(&text_or_empty(value.get("cwd"))),
            problem,
        }
    }
}

fn text_or_empty(field: Option<&Value>) -> String {
    match field {
        Some(Value::String(text)) => text.clone(),
        // A plain number is returned as its digits.
        Some(Value::Number(n)) => n.to_string(),
        _ => String::new(),
    }
}

/// Can this name a file directly inside the status directory? "", "." and ".." have
/// no forbidden character (`all` is true for an empty string), so they are named.
fn is_file_safe(id: &str) -> bool {
    !matches!(id, "" | "." | "..")
        && id
            .chars()
            .all(|c| matches!(c, '0'..='9' | 'A'..='Z' | 'a'..='z' | '-' | '_' | '.'))
}

/// Writes the characters that would break a one-line file as visible text, exactly as
/// the bash does through jq's @tsv: a tab becomes a backslash and a t, and so on. A
/// backslash is doubled, so the result can still be read back unambiguously.
fn escape_to_one_line(text: &str) -> String {
    let mut escaped = String::with_capacity(text.len());
    for c in text.chars() {
        match c {
            '\\' => escaped.push_str(r"\\"),
            '\t' => escaped.push_str(r"\t"),
            '\n' => escaped.push_str(r"\n"),
            '\r' => escaped.push_str(r"\r"),
            _ => escaped.push(c),
        }
    }
    escaped
}

pub struct Env {
    pub pane_id: String,
    pub time_now: u64,
    pub label_marker_exists: bool,
}

#[derive(Debug, PartialEq)]
pub enum Action {
    WriteStateFile {
        state: AgentState,
        session_id: String,
        cwd: String,
        time_now: u64,
        pane_id: String,
    },
    RemoveStateFile {
        session_id: String,
    },
    RemoveNotifyAndViewed {
        session_id: String,
    },
    RemoveHeartbeat {
        pane_id: String,
    },
    RunNotifier {
        state: AgentState,
        session_id: String,
        cwd: String,
    },
    RunLabeller {
        session_id: String,
        cwd: String,
    },
}

pub fn plan_actions(state: AgentState, payload: Payload, env: Env) -> Vec<Action> {
    let session_id: String = payload.session_id;
    let cwd: String = payload.cwd;
    let time_now: u64 = env.time_now;
    let pane_id: String = env.pane_id;
    let label_marker_exists: bool = env.label_marker_exists;
    match state {
        AgentState::Idle => vec![
            Action::WriteStateFile {
                state,
                session_id: session_id.clone(),
                cwd,
                time_now,
                pane_id,
            },
            Action::RemoveNotifyAndViewed { session_id },
        ],
        //labeller is only added to the action list of no label markers exists
        AgentState::Running => {
            let mut actions = vec![
                Action::WriteStateFile {
                    state,
                    session_id: session_id.clone(),
                    cwd: cwd.clone(),
                    time_now,
                    pane_id,
                },
                Action::RemoveNotifyAndViewed {
                    session_id: session_id.clone(),
                },
            ];
            if !label_marker_exists {
                actions.push(Action::RunLabeller { session_id, cwd })
            }
            actions
        }
        AgentState::Permission => vec![
            Action::WriteStateFile {
                state,
                session_id: session_id.clone(),
                cwd: cwd.clone(),
                time_now,
                pane_id,
            },
            Action::RunNotifier {
                state,
                session_id,
                cwd,
            },
        ],
        AgentState::Done => vec![
            Action::WriteStateFile {
                state,
                session_id: session_id.clone(),
                cwd: cwd.clone(),
                time_now,
                pane_id,
            },
            Action::RunNotifier {
                state,
                session_id,
                cwd,
            },
        ],
        AgentState::Clear => vec![
            Action::RemoveStateFile {
                session_id: session_id.clone(),
            },
            Action::RemoveNotifyAndViewed { session_id },
            Action::RemoveHeartbeat {
                pane_id: match pane_id.strip_prefix('%') {
                    Some(stripped_id) => stripped_id.to_string(),
                    None => pane_id, //either no id or an id without a '%' prefix
                },
            },
        ],
    }
}

#[cfg(test)]
mod state_tests {
    // `super` is the module this one sits in (state), so `*` brings in AgentState,
    // Payload, Env, Action and plan_actions. A child module can see its parent's private
    // fields, which is why these tests can build a Payload even before its fields
    // are `pub` (main.rs can't). Book ch. 7.3 and 11.1.
    use super::*;

    // These tests are the spec: SPEC.md's section for claude-record-state.sh, and
    // the fixtures named beside each test. Each one asserts the WHOLE list, in
    // order, so an extra action, a missing one or a change of order all fail.

    // --- inputs -------------------------------------------------------------------
    // Fixed values, so every expected action can be written out exactly. Changing
    // a field name in Payload or Env means changing it here, once.

    fn payload() -> Payload {
        Payload {
            session_id: "s1".to_string(),
            cwd: "/work/alpha".to_string(),
            problem: None,
        }
    }

    /// Pane %9, the clock at 1000, and no label-<sid> marker yet.
    fn env() -> Env {
        Env {
            pane_id: "%9".to_string(),
            time_now: 1000,
            label_marker_exists: false,
        }
    }

    /// The same, but markers/label-s1 already exists: the window is labelled.
    fn env_labelled() -> Env {
        Env {
            label_marker_exists: true,
            ..env() // struct update syntax: every other field from env(). Book ch. 5.1
        }
    }

    // --- expected actions -----------------------------------------------------------
    // Builders for what plan_actions() should return, so each test reads as a list.

    /// The state file line keeps the pane exactly as given, % included.
    fn write(state: AgentState) -> Action {
        Action::WriteStateFile {
            state,
            session_id: "s1".to_string(),
            cwd: "/work/alpha".to_string(),
            time_now: 1000,
            pane_id: "%9".to_string(),
        }
    }

    fn remove_markers() -> Action {
        Action::RemoveNotifyAndViewed {
            session_id: "s1".to_string(),
        }
    }

    fn notify(state: AgentState) -> Action {
        Action::RunNotifier {
            state,
            session_id: "s1".to_string(),
            cwd: "/work/alpha".to_string(),
        }
    }

    fn label() -> Action {
        Action::RunLabeller {
            session_id: "s1".to_string(),
            cwd: "/work/alpha".to_string(),
        }
    }

    // --- one test per behaviour -----------------------------------------------------

    /// idle-clears-markers: a new cycle, so the next `done` notifies again.
    #[test]
    fn idle_writes_state_and_clears_markers() {
        assert_eq!(
            plan_actions(AgentState::Idle, payload(), env()),
            vec![write(AgentState::Idle), remove_markers()]
        );
    }

    /// running-labels: no label marker yet, so the labeller runs.
    #[test]
    fn running_unlabelled_runs_the_labeller() {
        assert_eq!(
            plan_actions(AgentState::Running, payload(), env()),
            vec![write(AgentState::Running), remove_markers(), label()]
        );
    }

    /// running-already-labelled: the marker exists, so no labeller.
    #[test]
    fn running_already_labelled_skips_the_labeller() {
        assert_eq!(
            plan_actions(AgentState::Running, payload(), env_labelled()),
            vec![write(AgentState::Running), remove_markers()]
        );
    }

    /// permission-notifies: keeps every marker, runs the notifier, never labels.
    #[test]
    fn permission_runs_the_notifier_and_keeps_markers() {
        assert_eq!(
            plan_actions(AgentState::Permission, payload(), env()),
            vec![
                write(AgentState::Permission),
                notify(AgentState::Permission)
            ]
        );
    }

    /// done-notifies: the same, and no labeller even without a label marker.
    #[test]
    fn done_runs_the_notifier_and_keeps_markers() {
        assert_eq!(
            plan_actions(AgentState::Done, payload(), env()),
            vec![write(AgentState::Done), notify(AgentState::Done)]
        );
    }

    /// clear: removes the state file, the markers and THIS pane's heartbeat,
    /// hb/9: the pane number without its %. Writes nothing, runs nothing.
    #[test]
    fn clear_removes_everything_and_writes_nothing() {
        assert_eq!(
            plan_actions(AgentState::Clear, payload(), env()),
            vec![
                Action::RemoveStateFile {
                    session_id: "s1".to_string(),
                },
                remove_markers(),
                Action::RemoveHeartbeat {
                    pane_id: "9".to_string(),
                },
            ]
        );
    }

    /// pane-without-percent: TMUX_PANE=9 has no % to strip, so it stays 9
    /// (not an empty string, and not an error).
    #[test]
    fn clear_with_a_pane_without_percent_keeps_it_as_given() {
        let env = Env {
            pane_id: "9".to_string(),
            ..env()
        };
        assert_eq!(
            plan_actions(AgentState::Clear, payload(), env).last(),
            Some(&Action::RemoveHeartbeat {
                pane_id: "9".to_string(),
            })
        );
    }

    /// clear-other-pane: the heartbeat removed is TMUX_PANE's (%12 gives 12),
    /// whatever pane the state file named.
    #[test]
    fn clear_takes_the_heartbeat_of_this_pane() {
        let env = Env {
            pane_id: "%12".to_string(),
            ..env()
        };
        assert_eq!(
            plan_actions(AgentState::Clear, payload(), env).last(),
            Some(&Action::RemoveHeartbeat {
                pane_id: "12".to_string(),
            })
        );
    }

    // --- Payload::parse ---------------------------------------------------------
    // Steps 1 and 2: pulling the two fields out, and a session id that is missing,
    // empty or not a plain file name becoming "unknown". Step 3, the escaping of tabs
    // and newlines in the cwd, is at the end.

    /// Parses `raw` and returns (session_id, cwd), so each test is one line.
    /// A tuple rather than comparing two Payloads, because Payload derives
    /// neither PartialEq nor Debug, and assert_eq! needs both.
    fn parsed(raw: &str) -> (String, String) {
        let payload = Payload::parse(raw);
        (payload.session_id, payload.cwd)
    }

    /// Shorthand for the expected tuple.
    fn fields(session_id: &str, cwd: &str) -> (String, String) {
        (session_id.to_string(), cwd.to_string())
    }

    /// The normal case. Fails if the quotes from the JSON are kept ("\"s1\"").
    #[test]
    fn parse_reads_both_strings() {
        assert_eq!(
            parsed(r#"{"session_id":"s1","cwd":"/work/alpha"}"#),
            fields("s1", "/work/alpha")
        );
    }

    /// A real UserPromptSubmit payload: the other fields are ignored.
    #[test]
    fn parse_ignores_other_fields() {
        assert_eq!(
            parsed(
                r#"{"session_id":"s1","transcript_path":"/t.jsonl","cwd":"/work/alpha","hook_event_name":"UserPromptSubmit","prompt":"hi \"there\""}"#
            ),
            fields("s1", "/work/alpha")
        );
    }

    /// Stop's nested arrays carry their own keys; only the top level counts.
    #[test]
    fn parse_reads_the_top_level_only() {
        assert_eq!(
            parsed(r#"{"background_tasks":[{"session_id":"inner","cwd":"/inner"}]}"#),
            fields("unknown", "")
        );
    }

    /// numeric-session-id: a number becomes its digits; the cwd is kept.
    #[test]
    fn parse_turns_a_number_into_its_digits() {
        assert_eq!(
            parsed(r#"{"session_id":42,"cwd":"/work/alpha"}"#),
            fields("42", "/work/alpha")
        );
    }

    /// null-session-id: null is as missing (not the text "null"); the cwd is kept.
    #[test]
    fn parse_treats_null_as_missing() {
        assert_eq!(
            parsed(r#"{"session_id":null,"cwd":"/work/alpha"}"#),
            fields("unknown", "/work/alpha")
        );
    }

    /// missing-session-id and missing-cwd: each field stands on its own.
    #[test]
    fn parse_a_missing_field_is_empty_and_never_shifts() {
        assert_eq!(
            parsed(r#"{"cwd":"/work/alpha"}"#),
            fields("unknown", "/work/alpha")
        );
        assert_eq!(parsed(r#"{"session_id":"s1"}"#), fields("s1", ""));
        assert_eq!(parsed("{}"), fields("unknown", ""));
    }

    /// Not a string or a number (true, an object): empty, not its JSON text.
    #[test]
    fn parse_other_kinds_are_empty() {
        assert_eq!(
            parsed(r#"{"session_id":true,"cwd":{"a":1}}"#),
            fields("unknown", "")
        );
    }

    /// invalid-json, json-not-an-object, empty-stdin: never a panic, just empty.
    #[test]
    fn parse_bad_input_is_empty() {
        assert_eq!(parsed("not json {"), fields("unknown", ""));
        assert_eq!(parsed("[1,2,3]"), fields("unknown", ""));
        assert_eq!(parsed(""), fields("unknown", ""));
    }

    /// cwd-raw-tab: a raw tab inside a JSON string is invalid JSON, so the whole
    /// parse fails and the session id is lost too. Written as \t in this Rust
    /// string, which puts a real tab into the input (no literal tab in the file).
    #[test]
    fn parse_a_raw_tab_fails_the_whole_parse() {
        assert_eq!(
            parsed("{\"session_id\":\"s1\",\"cwd\":\"/work/a\tb\"}"),
            fields("unknown", "")
        );
    }

    /// Escapes are decoded by the parser: \" in the JSON is one quote character.
    #[test]
    fn parse_decodes_json_escapes() {
        assert_eq!(
            parsed(r#"{"session_id":"s1","cwd":"/work/say \"hi\""}"#),
            fields("s1", "/work/say \"hi\"")
        );
    }

    // --- step 2: the session id becomes a file name -----------------------------
    // SPEC.md: only [A-Za-z0-9._-], and not "", "." or "..". Anything else is
    // "unknown", so every write stays inside the status directory. These go
    // through parse() rather than a helper, so they hold however you split it up.

    /// The session id that parse() gives for {"session_id":"<id>"}.
    fn session_id_for(id: &str) -> String {
        Payload::parse(&format!(r#"{{"session_id":"{id}"}}"#)).session_id
    }

    /// Every allowed kind of character: upper, lower, digits, dot, underscore,
    /// dash. A real Claude Code id is a UUID, so letters, digits and dashes.
    #[test]
    fn session_id_plain_names_are_kept() {
        for id in [
            "fx-s1",
            "a.b_c-9",
            "ABC",
            "42",
            "367a67aa-767b-4d96-bf6f-ecb804ceedf2",
        ] {
            assert_eq!(session_id_for(id), id, "{id} should be kept");
        }
    }

    /// The three names that are made only of allowed characters (or none at
    /// all) but still are not a plain file: empty is no file, . is the status
    /// directory itself, and .. is its parent.
    #[test]
    fn session_id_empty_dot_and_dot_dot_are_unknown() {
        for id in ["", ".", ".."] {
            assert_eq!(session_id_for(id), "unknown", "{id:?} should be unknown");
        }
    }

    /// session-id-with-slash, and any other character outside the set: a slash,
    /// a space, a non-ASCII letter, a tab, a NUL. Each one fails on its own,
    /// so a check that forgets one of them fails here.
    #[test]
    fn session_id_any_other_character_is_unknown() {
        for id in [
            "../escape",
            "a/b",
            "has space",
            "café",
            r"tab\there",
            r"nul\u0000",
            "a:b",
            "*",
        ] {
            assert_eq!(session_id_for(id), "unknown", "{id:?} should be unknown");
        }
    }

    /// Three or more dots are allowed. The bash case rejects exactly '', . and
    /// .. or a character outside the set, and ... is a legal file name.
    #[test]
    fn session_id_three_dots_are_kept() {
        assert_eq!(session_id_for("..."), "...");
    }

    /// A number is checked like any other id: 42 is digits, so it is kept.
    /// (A negative number would be "-5", also all allowed characters.)
    #[test]
    fn session_id_a_number_goes_through_the_same_check() {
        assert_eq!(
            Payload::parse(r#"{"session_id":-5,"cwd":"/w"}"#).session_id,
            "-5"
        );
    }

    /// The check is on the session id only. A cwd is a path, so its slashes
    /// and spaces are kept.
    #[test]
    fn session_id_check_leaves_the_cwd_alone() {
        assert_eq!(
            parsed(r#"{"session_id":"s1","cwd":"/work/my project/../x"}"#),
            fields("s1", "/work/my project/../x")
        );
    }

    // --- what parse reports for the log -----------------------------------------

    /// A missing cwd is not a problem: only the session id names a file.
    #[test]
    fn parse_reports_no_problem_with_a_usable_payload() {
        assert_eq!(Payload::parse(r#"{"session_id":"s1"}"#).problem, None);
        assert_eq!(Payload::parse(r#"{"session_id":42}"#).problem, None);
    }

    /// Bad JSON and a bad id read differently. Fails if bad JSON is blamed on the id.
    #[test]
    fn parse_reports_the_cause() {
        for raw in ["not json {", ""] {
            let problem = Payload::parse(raw).problem.unwrap();
            assert!(problem.contains("JSON"), "{raw:?}: {problem}");
        }
        for raw in ["{}", r#"{"session_id":".."}"#, "[1,2,3]"] {
            let problem = Payload::parse(raw).problem.unwrap();
            assert!(problem.contains("session id"), "{raw:?}: {problem}");
        }
    }

    // --- step 3: the cwd stays on one line --------------------------------------

    /// cwd-tab, cwd-newline, cwd-backslash: each becomes two visible characters.
    /// (\r has no fixture; jq's @tsv escapes it in the same way.)
    #[test]
    fn cwd_control_characters_become_visible() {
        for (json, expected) in [
            (r"/a\tb", r"/a\tb"),
            (r"/a\nb", r"/a\nb"),
            (r"/a\rb", r"/a\rb"),
            (r"/a\\b", r"/a\\b"),
        ] {
            assert_eq!(
                parsed(&format!(r#"{{"session_id":"s1","cwd":"{json}"}}"#)),
                fields("s1", expected)
            );
        }
    }

    /// cwd-pipe, cwd-space-unicode: everything else is written as it is.
    #[test]
    fn cwd_other_characters_are_kept() {
        assert_eq!(
            parsed(r#"{"session_id":"s1","cwd":"/a|b/my project/café ✅"}"#),
            fields("s1", "/a|b/my project/café ✅")
        );
    }
}
