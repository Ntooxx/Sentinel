///| Fast zero-regex pattern scanners matching src/sentinel2/utils.py.

pub struct SecretHit {
  line : Int
  kind : String
  redacted : String
}

pub struct PatternHit {
  line : Int
  kind : String
}

fn is_word_char(c : UInt16) -> Bool {
  (c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()) ||
  (c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16()) ||
  (c >= '0'.to_int().to_uint16() && c <= '9'.to_int().to_uint16()) ||
  c == '_'.to_int().to_uint16()
}

fn is_alpha(c : UInt16) -> Bool {
  (c >= 'a'.to_int().to_uint16() && c <= 'z'.to_int().to_uint16()) ||
  (c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16())
}

fn is_digit(c : UInt16) -> Bool {
  c >= '0'.to_int().to_uint16() && c <= '9'.to_int().to_uint16()
}

fn is_alnum(c : UInt16) -> Bool {
  is_alpha(c) || is_digit(c)
}

fn is_space(c : UInt16) -> Bool {
  c == ' '.to_int().to_uint16() ||
  c == '\t'.to_int().to_uint16() ||
  c == '\r'.to_int().to_uint16()
}

///| Count lines matching Python's `count_lines(text)` = `len(text.splitlines())`.
pub fn count_lines(text : String) -> Int {
  let n = text.length()
  if n == 0 {
    return 0
  }
  let mut count = 0
  let mut i = 0
  while i < n {
    let c = text[i]
    if c == '\n'.to_int().to_uint16() {
      count = count + 1
    } else if c == '\r'.to_int().to_uint16() {
      count = count + 1
      if i + 1 < n && text[i + 1] == '\n'.to_int().to_uint16() {
        i = i + 1
      }
    }
    i = i + 1
  }
  let last = text[n - 1]
  if last != '\n'.to_int().to_uint16() && last != '\r'.to_int().to_uint16() {
    count = count + 1
  }
  count
}

fn match_at(s : String, pos : Int, needle : String) -> Bool {
  let nlen = needle.length()
  if pos + nlen > s.length() {
    return false
  }
  for i = 0; i < nlen; i = i + 1 {
    if s[pos + i] != needle[i] {
      return false
    }
  }
  true
}

fn match_at_ci(s : String, pos : Int, needle_lower : String) -> Bool {
  let nlen = needle_lower.length()
  if pos + nlen > s.length() {
    return false
  }
  for i = 0; i < nlen; i = i + 1 {
    let mut c = s[pos + i]
    if c >= 'A'.to_int().to_uint16() && c <= 'Z'.to_int().to_uint16() {
      c = c + 32
    }
    if c != needle_lower[i] {
      return false
    }
  }
  true
}

///| Count occurrences of \b(?:TODO|FIXME|XXX|HACK)\b.
pub fn count_todos(text : String) -> Int {
  let n = text.length()
  let mut count = 0
  let mut i = 0
  while i < n {
    let c = text[i]
    if (c == 'T'.to_int().to_uint16() ||
        c == 'F'.to_int().to_uint16() ||
        c == 'X'.to_int().to_uint16() ||
        c == 'H'.to_int().to_uint16()) &&
       (i == 0 || not(is_word_char(text[i - 1]))) {
      let mut mlen = 0
      if c == 'T'.to_int().to_uint16() && match_at(text, i, "TODO") {
        mlen = 4
      } else if c == 'F'.to_int().to_uint16() && match_at(text, i, "FIXME") {
        mlen = 5
      } else if c == 'X'.to_int().to_uint16() && match_at(text, i, "XXX") {
        mlen = 3
      } else if c == 'H'.to_int().to_uint16() && match_at(text, i, "HACK") {
        mlen = 4
      }
      if mlen > 0 && (i + mlen == n || not(is_word_char(text[i + mlen]))) {
        count = count + 1
        i = i + mlen
        continue
      }
    }
    i = i + 1
  }
  count
}

fn contains_ci(haystack : String, needle_lower : String) -> Bool {
  let hlen = haystack.length()
  let nlen = needle_lower.length()
  if nlen == 0 || nlen > hlen {
    return false
  }
  for i = 0; i <= hlen - nlen; i = i + 1 {
    if match_at_ci(haystack, i, needle_lower) {
      return true
    }
  }
  false
}

fn looks_like_placeholder(value : String) -> Bool {
  let tokens : FixedArray[String] = [
    "example", "placeholder", "changeme", "change_me", "your_", "dummy",
    "sample", "test", "fake", "mock", "xxxx", "0000", "1234", "redact",
    "insert", "replace",
  ]
  for i = 0; i < tokens.length(); i = i + 1 {
    if contains_ci(value, tokens[i]) {
      return true
    }
  }
  false
}

fn redact_secret(value : String) -> String {
  let n = value.length()
  if n <= 8 {
    return "***"
  }
  let sb = StringBuilder::new()
  for i = 0; i < 4; i = i + 1 {
    sb.write_char(value[i].to_int().unsafe_to_char())
  }
  sb.write_string("...")
  for i = n - 4; i < n; i = i + 1 {
    sb.write_char(value[i].to_int().unsafe_to_char())
  }
  sb.to_string()
}

fn slice_str(s : String, start : Int, end : Int) -> String {
  let sb = StringBuilder::new(size_hint=end - start)
  for i = start; i < end; i = i + 1 {
    sb.write_char(s[i].to_int().unsafe_to_char())
  }
  sb.to_string()
}

fn check_call_pattern(line : String, name : String, disallow_dot : Bool) -> Bool {
  let n = line.length()
  let nlen = name.length()
  for i = 0; i <= n - nlen; i = i + 1 {
    if match_at(line, i, name) {
      let ok_before = if i == 0 {
        true
      } else {
        let prev = line[i - 1]
        if disallow_dot {
          not(is_word_char(prev)) && prev != '.'.to_int().to_uint16()
        } else {
          not(is_word_char(prev))
        }
      }
      if ok_before {
        let mut j = i + nlen
        while j < n && is_space(line[j]) {
          j = j + 1
        }
        if j < n && line[j] == '('.to_int().to_uint16() {
          return true
        }
      }
    }
  }
  false
}

///| Find dangerous patterns matching src/sentinel2/utils.py::find_dangerous_patterns.
pub fn find_dangerous_patterns(text : String, limit : Int) -> Array[PatternHit] {
  let found : Array[PatternHit] = []
  let n = text.length()
  let mut line_num = 1
  let mut start = 0
  while start < n && found.length() < limit {
    let mut end = start
    while end < n && text[end] != '\n'.to_int().to_uint16() && text[end] != '\r'.to_int().to_uint16() {
      end = end + 1
    }
    let line = slice_str(text, start, end)
    let mut kind = ""
    if check_call_pattern(line, "eval", true) {
      kind = "eval"
    } else if check_call_pattern(line, "exec", true) {
      kind = "exec"
    } else if check_call_pattern(line, "os.system", false) {
      kind = "os.system"
    } else if (contains_ci(line, "subprocess.run(") ||
               contains_ci(line, "subprocess.call(") ||
               contains_ci(line, "subprocess.popen(") ||
               contains_ci(line, "subprocess.check_output(")) &&
              contains_ci(line, "shell") && contains_ci(line, "true") {
      kind = "subprocess shell=True"
    } else if check_call_pattern(line, "pickle.loads", false) {
      kind = "pickle.loads"
    } else if check_call_pattern(line, "yaml.load", false) && not(contains_ci(line, "safeloader")) {
      kind = "yaml.load without SafeLoader"
    }
    if kind.length() > 0 {
      found.push({ line: line_num, kind })
    }
    if end < n && text[end] == '\r'.to_int().to_uint16() && end + 1 < n && text[end + 1] == '\n'.to_int().to_uint16() {
      start = end + 2
    } else {
      start = end + 1
    }
    line_num = line_num + 1
  }
  found
}

///| Find debug patterns matching src/sentinel2/utils.py::find_debug_patterns.
pub fn find_debug_patterns(text : String, limit : Int) -> Array[PatternHit] {
  let found : Array[PatternHit] = []
  let n = text.length()
  let mut line_num = 1
  let mut start = 0
  while start < n && found.length() < limit {
    let mut end = start
    while end < n && text[end] != '\n'.to_int().to_uint16() && text[end] != '\r'.to_int().to_uint16() {
      end = end + 1
    }
    let line = slice_str(text, start, end)
    if contains_ci(line, "debug") && contains_ci(line, "true") {
      // Check DEBUG = True
      let mut matched = false
      let ln = line.length()
      for i = 0; i + 5 <= ln; i = i + 1 {
        if match_at_ci(line, i, "debug") &&
           (i == 0 || not(is_word_char(line[i - 1]))) {
          let mut j = i + 5
          while j < ln && is_space(line[j]) { j = j + 1 }
          if j < ln && line[j] == '='.to_int().to_uint16() {
            j = j + 1
            while j < ln && is_space(line[j]) { j = j + 1 }
            if match_at_ci(line, j, "true") &&
               (j + 4 == ln || not(is_word_char(line[j + 4]))) {
              found.push({ line: line_num, kind: "debug mode enabled" })
              matched = true
              break
            }
          }
        }
      }
      if not(matched) && contains_ci(line, ".run(") {
        found.push({ line: line_num, kind: "flask debug enabled" })
      }
    }
    if end < n && text[end] == '\r'.to_int().to_uint16() && end + 1 < n && text[end + 1] == '\n'.to_int().to_uint16() {
      start = end + 2
    } else {
      start = end + 1
    }
    line_num = line_num + 1
  }
  found
}

///| Find likely secrets matching src/sentinel2/utils.py::find_secrets.
pub fn find_secrets(text : String, limit : Int) -> Array[SecretHit] {
  let found : Array[SecretHit] = []
  let n = text.length()
  let mut line_num = 1
  let mut start = 0
  while start < n && found.length() < limit {
    let mut end = start
    while end < n && text[end] != '\n'.to_int().to_uint16() && text[end] != '\r'.to_int().to_uint16() {
      end = end + 1
    }
    let eff_end = if end - start > 4000 { start + 4000 } else { end }
    let line = slice_str(text, start, eff_end)
    let ln = line.length()
    let mut hit_kind = ""
    let mut hit_val = ""
    // Fast prefix checks for known secret formats
    for i = 0; i < ln; i = i + 1 {
      let c = line[i]
      let prev_ok = i == 0 || not(is_word_char(line[i - 1]))
      if prev_ok && c == 'A'.to_int().to_uint16() && match_at(line, i, "AKIA") && i + 20 <= ln {
        let mut ok = true
        for k = 4; k < 20; k = k + 1 {
          let ch = line[i + k]
          if not((ch >= '0'.to_int().to_uint16() && ch <= '9'.to_int().to_uint16()) ||
                 (ch >= 'A'.to_int().to_uint16() && ch <= 'Z'.to_int().to_uint16())) {
            ok = false
            break
          }
        }
        if ok {
          hit_kind = "AWS access key"
          hit_val = slice_str(line, i, i + 20)
          break
        }
      } else if prev_ok && c == 'g'.to_int().to_uint16() && (match_at(line, i, "ghp_") || match_at(line, i, "gho_") || match_at(line, i, "ghu_") || match_at(line, i, "ghs_") || match_at(line, i, "ghr_")) && i + 40 <= ln {
        let mut ok = true
        for k = 4; k < 40; k = k + 1 {
          if not(is_alnum(line[i + k])) { ok = false; break }
        }
        if ok {
          hit_kind = "GitHub token"
          hit_val = slice_str(line, i, i + 40)
          break
        }
      } else if prev_ok && c == 's'.to_int().to_uint16() && match_at(line, i, "sk-") && i + 23 <= ln {
        let mut j = i + 3
        while j < ln && (is_alnum(line[j]) || line[j] == '-'.to_int().to_uint16() || line[j] == '_'.to_int().to_uint16()) {
          j = j + 1
        }
        if j - i >= 23 {
          hit_kind = "OpenAI-style API key"
          hit_val = slice_str(line, i, j)
          break
        }
      } else if c == 'x'.to_int().to_uint16() && match_at(line, i, "xox") && i + 15 <= ln {
        let t = line[i + 3]
        if (t == 'b'.to_int().to_uint16() || t == 'p'.to_int().to_uint16() || t == 'a'.to_int().to_uint16() || t == 'r'.to_int().to_uint16()) && line[i + 4] == '-'.to_int().to_uint16() {
          let mut j = i + 5
          while j < ln && (is_alnum(line[j]) || line[j] == '-'.to_int().to_uint16()) {
            j = j + 1
          }
          if j - i >= 15 {
            hit_kind = "Slack token"
            hit_val = slice_str(line, i, j)
            break
          }
        }
      } else if c == '-'.to_int().to_uint16() && match_at(line, i, "-----BEGIN ") && contains_ci(line, "private key-----") {
        hit_kind = "private key block"
        hit_val = "-----BEGIN PRIVATE KEY-----"
        break
      }
    }
    if hit_kind.length() > 0 && not(looks_like_placeholder(hit_val)) {
      found.push({ line: line_num, kind: hit_kind, redacted: redact_secret(hit_val) })
    }
    if end < n && text[end] == '\r'.to_int().to_uint16() && end + 1 < n && text[end + 1] == '\n'.to_int().to_uint16() {
      start = end + 2
    } else {
      start = end + 1
    }
    line_num = line_num + 1
  }
  found
}
