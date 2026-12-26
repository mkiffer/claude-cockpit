//handle the state of an agents session
use clap::ValueEnum;

#[derive(Clone, Copy, ValueEnum, Debug, PartialEq)]
pub enum AgentState {
    Idle,
    Running,
    Permission,
    Done,
    Clear,
}

pub struct Payload {
    pub session_id: String,
    pub cwd: String,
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
}
