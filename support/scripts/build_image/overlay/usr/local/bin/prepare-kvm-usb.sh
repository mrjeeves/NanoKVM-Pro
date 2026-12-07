#!/bin/sh
# Keep the gadget's identity across updates and USB modes.
managed_kvm_serial() (
    # The USB data volume can be exFAT, read-only, or exported to the host.
    serial_file=/etc/nanokvm-usb-serial
    if [ ! -e "$serial_file" ]; then
        uuid=$(tr -d '-' </proc/sys/kernel/random/uuid) || exit 1
        candidate=CEC$(printf '%s' "$uuid" | tr 'a-f' 'A-F')
        printf '%s\n' "$candidate" | grep -Eq '^CEC[0-9A-F]{32}$' || exit 1
        umask 077
        tmp=$(mktemp "${serial_file}.XXXXXX") || exit 1
        trap 'rm -f "$tmp"' EXIT
        printf '%s\n' "$candidate" >"$tmp" || exit 1
        # Another gadget startup may have installed the serial first.
        ln "$tmp" "$serial_file" 2>/dev/null || [ -f "$serial_file" ] || exit 1
    fi
    serial=$(cat "$serial_file") || exit 1
    [ "${#serial}" -eq 35 ] || exit 1
    printf '%s\n' "$serial" | grep -Eq '^CEC[0-9A-F]{32}$' || exit 1
    printf '%s\n' "$serial"
)

# The vendor prestart copies /kvmapp into /dev/shm. The staged script runs
# at boot, while the persistent one is also used for USB mode changes.
# Adapt only the two known stock assignments (normal and HID-only).
prepare_usb_script() (
    script=$1
    [ -f "$script" ] && [ -r "$script" ] || exit 1
    stock="    echo '0123456789ABCDEF' >strings/0x409/serialnumber"
    count=$(grep -Fxc "$stock" "$script" || true)
    if [ "$count" -eq 0 ] && [ "$(grep -Fxc "$KVM_USB_SERIAL_LINE" "$script")" -eq 2 ]; then
        exit 0
    fi
    if [ "$count" -ne 2 ]; then
        echo "Unrecognized NanoKVM Pro USB setup: $script" >&2
        exit 1
    fi
    tmp=$(mktemp "$script.XXXXXX") || exit 1
    trap 'rm -f "$tmp"' EXIT
    awk -v stock="$stock" '$0 == stock { print ENVIRON["KVM_USB_SERIAL_LINE"]; next } { print }' \
        "$script" >"$tmp" || exit 1
    bash -n "$tmp" && chmod --reference="$script" "$tmp" && mv -f "$tmp" "$script"
)
KVM_USB_SERIAL_LINE='    cat /etc/nanokvm-usb-serial >strings/0x409/serialnumber 2>/dev/null || echo 0123456789ABCDEF >strings/0x409/serialnumber'
export KVM_USB_SERIAL_LINE
managed_kvm_serial >/dev/null || exit 1
status=0
for script in /kvmapp/scripts/usbdev.sh /dev/shm/kvmapp/scripts/usbdev.sh; do
    prepare_usb_script "$script" || status=1
done
exit "$status"
