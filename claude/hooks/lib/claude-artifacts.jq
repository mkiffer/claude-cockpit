# Extract fenced ```html and ```svg code blocks from Claude Code transcript lines.
# Used with `jq -j -L <lib> 'include "claude-artifacts"; artifact_records'` by
# artifacts/claude-artifact-list.sh.
#
# Emits NUL-terminated records:  <ext>\t<title>\t|<body-text>\0
# The leading `|` on field 3 keeps bash `IFS=$'\t' read -r -d ''` from stripping
# leading or trailing tabs in the HTML/SVG body.

def _clean_label:
  gsub("<[^>]*>"; " ")
  | gsub("[[:cntrl:]]+"; " ")
  | gsub(" +"; " ")
  | sub("^ +"; "")
  | sub(" +$"; "")
  | .[0:56];

def _infer_title($ext; $body):
  (
    ($body | capture("(?is)<title[^>]*>(?<t>.*?)</title>").t // null),
    ($body | capture("(?is)<h1[^>]*>(?<t>.*?)</h1>").t // null),
    ($body | capture("(?is)<h2[^>]*>(?<t>.*?)</h2>").t // null),
    ($body | capture("(?s)<!--\\s*(?<t>.*?)\\s*-->").t // null)
  )
  | select(. != null)
  | _clean_label
  | select(length > 0);

def _assistant_texts:
  select(.type == "assistant")
  | .message.content
  | if type == "string" then .
    elif type == "array" then .[]? | select(.type == "text") | .text // empty
    else empty
    end;

def artifact_blocks:
  _assistant_texts
  | [match("(?ims)^[ \\t]*```(?<lang>html|htm|svg)(?:[ \\t]+[^\\n]*)?\\n(?<body>.*?)^[ \\t]*```"; "g")]
  | .[]
  | (.captures[0].string | ascii_downcase | if . == "htm" then "html" else . end) as $ext
  | .captures[1].string as $body
  | select(($body | gsub("[[:space:]]+"; "") | length) > 0)
  | {
      ext: $ext,
      title: (first(_infer_title($ext; $body)) // (if $ext == "svg" then "SVG graphic" else "HTML snippet" end)),
      body: $body
    };

def artifact_records:
  artifact_blocks
  | "\(.ext)\t\(.title)\t|\(.body)\u0000";
