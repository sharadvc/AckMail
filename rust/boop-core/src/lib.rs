//! Small, allocation-free IMAP primitives used by the macOS client.

fn find_crlf(bytes: &[u8], scanned: usize) -> Option<usize> {
    let start = scanned.saturating_sub(1).min(bytes.len());
    bytes[start..].windows(2).position(|pair| pair == b"\r\n").map(|i| start + i)
}

/// Returns the offset of the next CRLF or -1. `ptr` must point to `len` readable bytes.
#[no_mangle]
pub unsafe extern "C" fn boop_find_crlf(ptr: *const u8, len: usize, scanned: usize) -> isize {
    if ptr.is_null() || len < 2 { return -1; }
    let bytes = std::slice::from_raw_parts(ptr, len);
    find_crlf(bytes, scanned).map_or(-1, |i| i as isize)
}

/// Writes UIDs above `known` (or all UIDs if `has_known` is false) into `out`.
/// Input and output must each reference `len` elements and must not overlap.
#[no_mangle]
pub unsafe extern "C" fn boop_new_uids(input: *const u32, len: usize, known: u32, has_known: bool, out: *mut u32) -> usize {
    if input.is_null() || out.is_null() || len == 0 { return 0; }
    let values = std::slice::from_raw_parts(input, len);
    let output = std::slice::from_raw_parts_mut(out, len);
    let mut count = 0;
    for &uid in values {
        if !has_known || uid > known { output[count] = uid; count += 1; }
    }
    count
}

/// Decode quoted-printable into an output buffer of at least `len` bytes.
#[no_mangle]
pub unsafe extern "C" fn boop_decode_qp(input: *const u8, len: usize, output: *mut u8) -> usize {
    if input.is_null() || output.is_null() || len == 0 { return 0; }
    let bytes = std::slice::from_raw_parts(input, len);
    let out = std::slice::from_raw_parts_mut(output, len);
    let mut i = 0;
    let mut n = 0;
    while i < len {
        if bytes[i] == b'=' {
            if bytes.get(i + 1) == Some(&b'\n') { i += 2; continue; }
            if bytes.get(i + 1) == Some(&b'\r') && bytes.get(i + 2) == Some(&b'\n') { i += 3; continue; }
            if i + 2 < len {
                let hex = |b: u8| -> Option<u8> {
                    match b { b'0'..=b'9' => Some(b-b'0'), b'A'..=b'F' => Some(b-b'A'+10), b'a'..=b'f' => Some(b-b'a'+10), _ => None }
                };
                if let (Some(h), Some(l)) = (hex(bytes[i+1]), hex(bytes[i+2])) {
                    out[n] = (h << 4) | l; n += 1; i += 3; continue;
                }
            }
        }
        out[n] = bytes[i]; n += 1; i += 1;
    }
    n
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn finds_complete_and_split_lines() {
        assert_eq!(find_crlf(b"hello\r\nnext", 0), Some(5));
        assert_eq!(find_crlf(b"hello\r\n", 6), Some(5));
        assert_eq!(find_crlf(b"hello\r", 0), None);
        assert_eq!(find_crlf(b"", usize::MAX), None);
    }
    #[test]
    fn decodes_quoted_printable_and_preserves_invalid_sequences() {
        let input = b"Hi=20there=0Asoft=\r\nline=ZZ=";
        let mut out = vec![0; input.len()];
        let n = unsafe { boop_decode_qp(input.as_ptr(), input.len(), out.as_mut_ptr()) };
        assert_eq!(&out[..n], b"Hi there\nsoftline=ZZ=");
    }
    #[test]
    fn selects_only_new_uids() {
        let input = [2, 10, 4, 20];
        let mut out = [0; 4];
        let n = unsafe { boop_new_uids(input.as_ptr(), input.len(), 4, true, out.as_mut_ptr()) };
        assert_eq!(&out[..n], &[10, 20]);
        let n = unsafe { boop_new_uids(input.as_ptr(), input.len(), 0, false, out.as_mut_ptr()) };
        assert_eq!(&out[..n], &input);
    }
}
