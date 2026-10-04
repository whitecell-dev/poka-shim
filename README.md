# poka-shim

> **Path-independent runtime shims for AI agent tool/shell boundaries.**

AI agents stochastically alternate between calling dedicated harness tools (like ripgrep) and executing raw shell commands (`grep`, `find`). **poka-shim** intercepts shell commands at the execution boundary and translates them into high-performance, gitignore-aware native binaries, making agent tool selection path-independent.

### Verdict: PARTIAL (Automated Verification)
- **v0 Naive Shim:** Differential analysis isolates structural execution divergence (e.g., BRE syntax mismatches).
- **v1 POSIX-AWK Shim:** 48/48 regex matrix equivalence; corpus error rate reduced from 44 material + 4 errors to 3 material + 0 errors across hermetic container trials.
