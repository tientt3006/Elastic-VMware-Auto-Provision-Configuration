### Storage and Partitioning Layout (RHEL 9.6 - Expandable LVM)
bootloader --location=mbr --boot-drive=${device}
zerombr
clearpart --all --initlabel --drives=${device}

%{ if firmware == "bios" ~}
part /boot --fstype="xfs" --ondisk=${device} --size=1024 --label=boot
%{ else ~}
part /boot/efi --fstype="efi" --ondisk=${device} --size=512 --fsoptions="umask=0077,shortname=winnt" --label=efi
part /boot --fstype="xfs" --ondisk=${device} --size=1024 --label=boot
%{ endif ~}
part pv.01 --fstype="lvmpv" --ondisk=${device} --size=100 --grow

volgroup vg_rhel --pesize=4096 pv.01
%{ if use_swap ~}
logvol swap --fstype="swap" --name=lv_swap --vgname=vg_rhel --size=${swap_size_mb} --label=swap
%{ endif ~}
logvol / --fstype="xfs" --name=lv_root --vgname=vg_rhel --size=10240 --grow --label=root
