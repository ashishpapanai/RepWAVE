#pragma once
#ifdef __cplusplus
extern "C" {
#endif
int repwave_generate(const char *path, const char *input, char *output, int capacity);
/// Grammar-constrained completion for planning and swaps. The model stays loaded between calls
/// (one at a time). Returns 0 on success; output is NUL-terminated.
int repwave_complete(const char *path, const char *prompt, const char *grammar, int max_tokens, int n_ctx, char *output, int capacity);
/// Free the cached model (call when switching or deleting models).
void repwave_unload(void);
#ifdef __cplusplus
}
#endif
