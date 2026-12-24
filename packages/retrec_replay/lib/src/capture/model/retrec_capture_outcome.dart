/// Native can confirm an [unchanged] frame with a health message alone. An [invalidated] attempt was dropped
/// deliberately. [privacyDiscarded] distinguishes drops caused by uncertain mask coverage before handoff.
/// [failed] means the attempt could not produce a readable capture.
enum RetrecCaptureOutcome { accepted, unchanged, busy, rejected, failed, invalidated, privacyDiscarded }
