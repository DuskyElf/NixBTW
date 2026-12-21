# The asus disk is all f2fs with zstd compression, root grown to 200 GiB

Both filesystems on the laptop's only disk are f2fs with zstd:3 compression, root growing from 115 GiB btrfs to 200 GiB and home taking the remainder, because random 4K overwrites amplify 11.9x on btrfs against 1.4x with nodatacow on this disk. Compression here is three aligned parts, mkfs with `extra_attr,compression`, mount with `compress_algorithm=zstd:3` and `compress_mode=fs`, and `chattr +c` on the install mounts before `nixos-install`, and the third is load-bearing because otherwise the store is written uncompressed and stays that way. The stock kernel already carries f2fs compression support, so no kernel patch is involved.

## Consequences

- `du` and `df` overstate usage on a fresh tree until `f2fs_io release_cblocks` runs, which the migration runbook records so nobody concludes compression failed from `du` alone.
- Reversing this layout is a reinstall-scale decision, which is why the layout lives in the asus host files and only an install reads it.
