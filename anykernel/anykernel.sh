### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
# global properties
properties() { '
kernel.string=Senna GKI 5.10.269 kernel-only
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=RE5860
device.name2=RMX3706
device.name3=RMX3708
device.name4=RMX3709
device.name5=RMX3709TR
device.name6=REE2B2L1
device.name7=senna
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
# boot shell variables
# This device uses boot header v4, so init_boot exists (8 MiB) next to boot
# (192 MiB). The kernel Image lives in boot; BLOCK=auto would try init_boot
# first and abort with "New image larger than target partition".
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# boot install (GKI kernel-only image: skip ramdisk unpack/repack)
split_boot;
flash_boot;
## end boot install
