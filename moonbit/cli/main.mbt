///| Native CLI batch analyzer for Sentinel 2.0.
/// Reads tab-separated lines from stdin:
///   abspath\trelpath\tlanguage\trole\tsize\tmtime_ns\tflags
/// where flags is a 4-char bitmask "STCM" (is_source, is_test, is_config, is_manifest).
/// Emits one JSON line per file to stdout.

extern "C" fn sentinel_read_stdin_line() -> Bytes = "sentinel_read_stdin_line"

#borrow(path)
extern "C" fn sentinel_read_file_bytes(path : Bytes) -> Bytes = "sentinel_read_file_bytes"

fn str_to_utf8_bytes(s : String) -> Bytes {
  // ASCII / UTF-8 path encoding
  let n = s.length()
  let arr : FixedArray[Byte] = FixedArray::make(n, b'\x00')
  for i = 0; i < n; i = i + 1 {
    arr[i] = (s[i].to_int() & 0xff).to_byte()
  }
  Bytes::from_array(arr)
}

fn split_tabs(s : String) -> Array[String] {
  let parts : Array[String] = []
  let n = s.length()
  let mut start = 0
  for i = 0; i <= n; i = i + 1 {
    if i == n || s[i] == '\t'.to_int().to_uint16() {
      let sb = StringBuilder::new(size_hint=i - start)
      for j = start; j < i; j = j + 1 {
        sb.write_char(s[j].to_int().unsafe_to_char())
      }
      parts.push(sb.to_string())
      start = i + 1
    }
  }
  parts
}

fn parse_int(s : String) -> Int {
  let mut v = 0
  for i = 0; i < s.length(); i = i + 1 {
    let c = s[i].to_int()
    if c >= 48 && c <= 57 {
      v = v * 10 + (c - 48)
    }
  }
  v
}

fn main {
  while true {
    let raw = sentinel_read_stdin_line()
    if raw.length() == 0 {
      break
    }
    let (line, _) = @core.decode_utf8(raw)
    if line.length() == 0 {
      continue
    }
    let parts = split_tabs(line)
    if parts.length() < 7 {
      continue
    }
    let abspath = parts[0]
    let relpath = parts[1]
    let language = parts[2]
    let role = parts[3]
    let size = parse_int(parts[4])
    let mtime_ns = parts[5]
    let flags = parts[6]
    let is_source = flags.length() > 0 && flags[0] == '1'.to_int().to_uint16()
    let is_test = flags.length() > 1 && flags[1] == '1'.to_int().to_uint16()
    let is_config = flags.length() > 2 && flags[2] == '1'.to_int().to_uint16()
    let is_manifest = flags.length() > 3 && flags[3] == '1'.to_int().to_uint16()

    let data = sentinel_read_file_bytes(str_to_utf8_bytes(abspath))
    let out = @core.analyze_file_json(
      relpath,
      language,
      role,
      size,
      mtime_ns,
      data,
      is_source,
      is_test,
      is_config,
      is_manifest,
    )
    println(out)
  }
}
