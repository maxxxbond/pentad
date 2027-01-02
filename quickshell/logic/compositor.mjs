// Compatibility entry point for the Shell. The implementation is the offline
// Pentad Core snapshot pinned in core/shell-desktop-model.json; update the owner first.
export {
    KINDS, ENVIRONMENT, detectKind, detectKindWith, capabilities, addressForId,
    idForAddress, transformNumber, workspaceNumber, createDesktopModel, rowsSignature,
} from './core/shell-desktop-model.mjs';
