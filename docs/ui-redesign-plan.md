# UI redesign plan

## Direction

A compact device-control interface with cobalt actions, cool neutral surfaces,
clear typography, and a distinctive BLE discovery illustration. All product text
remains English. Remove the global DEVELOPMENT banner as requested; retain honest
backend/authentication outcomes and optional diagnostic details.

Colors: cobalt #3D5AFE, ink #1B2740, background #F5F7FC, white #FFFFFF,
muted text #65728A, signal mint #B6E9D5. Dark mode uses equivalent semantic tokens.
Use the platform font with a deliberate 12/14/16/20/28/34 type scale.

## Implementation

1. Centralize theme tokens, surfaces, buttons, inputs, and navigation appearance.
2. Replace PageFrame's banner with consistent navigation and page spacing.
3. Redesign Overview with a prominent BLE entry, compact NFC/devices actions,
   and real adapter status; introduce Overview/Devices/Settings bottom navigation.
4. Redesign scanner, NFC, device list/detail/GATT, settings and dialogs using shared
   panels, status pills, empty/error states, and accessible controls.
5. Keep existing BLE/NFC/repository/protocol logic and lifecycle behavior intact.
6. Add widget coverage for removed banner, navigation, responsive layouts, theme,
   scanner controls, NFC writer, and unchanged connection cleanup.
7. Run make check, simulator integration tests and inspect actual screenshots.

## Interaction constraints

Use actual provider state; do not invent devices, connectivity, or registration.
Keep targets at least 48 logical pixels, support text scaling and narrow screens,
and disable decorative scanning motion when reduced motion is requested.
Avoid new packages, network font downloads, or new persistence.
