# Tune the asus kernel for this laptop, and assert the tuning so a bump cannot silently revert it

The kernel this laptop runs is not nixpkgs' cloud-shaped configuration. It drops the per-CPU state for 512 CPUs, KFENCE sampling, memory hotplug and DAMON, thousands of modules for absent hardware, and the debug tax, keeps `INIT_ON_ALLOC` because it is an uninitialised-memory mitigation rather than debug scaffolding, and keeps HZ 1000, full preemption, and NUMA each for a stated reason. Kernel options a bump could silently rewrite are asserted in CI before the build, in `.github/kernel-asserts/asus.txt`, because the generator's error silencing otherwise lets a renamed symbol or a select-rewritten value pass unnoticed. The tuning lives beside the asus host, not in shared modules, because it describes this one laptop's hardware.

## Consequences

- A kernel bump that reverts a tuned setting fails in seconds rather than after a two-hour build and a working-but-different boot.
- Changing the tuning is a host decision with reasons recorded beside it, not an incidental effect of a pin move.
- The kernel is the one artifact built off-machine, so its config and its cache identity must move together.
