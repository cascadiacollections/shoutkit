//! Optional C ABI. Not linked into the iOS app.
//!
//! Build (opt-in):
//!   rustc --crate-type staticlib -C panic=abort c-abi/bridge.rs -o build/librattle_icy.a

include!("../src/icy_cabi.rs");

#[no_mangle]
pub extern "C" fn icy_metadata_step(value: *const u8, value_len: usize) -> usize {
    if value.is_null() {
        return 0;
    }
    let slice = unsafe { std::slice::from_raw_parts(value, value_len) };
    metadata_step(slice)
}

#[no_mangle]
pub extern "C" fn icy_demux_audio(
    step: usize,
    input: *const u8,
    input_len: usize,
    audio_out: *mut u8,
    audio_cap: usize,
) -> usize {
    if input.is_null() || audio_out.is_null() {
        return 0;
    }
    let slice = unsafe { std::slice::from_raw_parts(input, input_len) };
    let out = demux(step, slice);
    let n = out.audio.len().min(audio_cap);
    unsafe {
        std::ptr::copy_nonoverlapping(out.audio.as_ptr(), audio_out, n);
    }
    n
}
