/** Public widget contract for Quickshell 0.3.2+. QML receives these as initial properties. */
/** `sidebar-left` / `left-menu` is the fixed left panel: only manifests with a `tool` block appear there. */
export type WidgetSlot = 'navigation' | 'telemetry' | 'center' | 'island-panel' | 'tools' | 'system' | 'sidebar-left' | 'sidebar-right';
export type WidgetZone = 'left-menu' | 'left' | 'center' | 'right' | 'right-menu';
/** Cells on the island panel: S 1x1, M 2x1, L 2x2, XL 2x3, XXL 3x3 (a cell is 144 px, gaps 12 px). */
export type CardSize = 'S' | 'M' | 'L' | 'XL' | 'XXL';
export type WidgetSize = 'icon' | 'row' | 'tile' | 'label' | 'full' | CardSize;
export type SettingValue = string | number | boolean;
/** Optional additive QML control presentation on hosts that ship PentadIconAction; not a manifest field. */
export type IconActionPresentation = 'quiet' | 'circle' | 'grouped';
export type State<T> =
  | { readonly kind: 'starting' }
  | { readonly kind: 'ready'; readonly value: T }
  | { readonly kind: 'unavailable'; readonly reason: string }
  | { readonly kind: 'error'; readonly message: string };
export type Result = { readonly ok: true } | {
  readonly ok: false;
  readonly reason: 'unavailable' | 'device-removed' | 'denied' | 'timeout' | 'unsupported' | 'conflict' | 'io'
    | 'safe-mode' | 'preview' | 'superseded' | 'invalid-response' | 'service-missing' | 'service-stopped'
    | 'cancelled' | 'busy' | 'invalid-input';
  readonly message?: string;
};
export type Failure = Exclude<Result, { readonly ok: true }>;
export interface Context {
  readonly outputId: string;
  readonly slot: WidgetSlot;
  readonly compact: boolean;
  readonly preview: boolean;
  /** Inline menu hosts set false when the containing menu is closed. */
  readonly presented?: boolean;
  readonly placementZone?: WidgetZone;
  readonly placementSize?: WidgetSize;
  /**
   * Set only while `preview` is true, by a host that shows the widget in a chosen state (the live
   * stand in Settings). A view that declares `previewStates: true` draws that state with sample text.
   */
  readonly previewState?: 'ready' | 'unavailable' | 'error';
}
export interface SettingsFieldMetadata {
  key: string;
  help?: string;
  group?: string;
  showWhen?: { key: string; equals: SettingValue };
}
export interface SettingsOption {
  value: SettingValue;
  label: string;
}
/**
 * A catalog an external widget ships as `catalogs/<code>.json`, for the interface language `<code>`.
 * Keys are the widget's English text (`"context|text"` for one meaning); a plural message is keyed by
 * its singular English form and gives the forms its rule returns. Missing text falls back to the
 * interface catalog, then to English.
 */
export interface WidgetCatalog {
  /** Default `one-other`. */
  plural?: 'one-other' | 'zero-one-other' | 'east-slavic' | 'west-slavic' | 'polish' | 'none';
  messages: Record<string, string | Partial<Record<'one' | 'few' | 'many' | 'other', string>>>;
}
/** Labels are English and translated by the host; labelKey is a literal fallback. */
export type SettingsField = SettingsFieldMetadata
  & ({ label: string; labelKey?: string } | { label?: string; labelKey: string })
  & (
    | { kind: 'text'; default?: string }
    | { kind: 'integer' | 'number'; default?: number; min?: number; max?: number; step?: number }
    | { kind: 'boolean'; default?: boolean }
    | { kind: 'select'; default?: SettingValue; options: SettingsOption[] }
    | { kind: 'color'; default?: string }
  );
export interface ExtensionAction {
  id: string; title: string; icon?: string; kinds: ('app' | 'file')[];
  /** A field is valid only for its single result kind. Omit for category-only context. */
  fields?: [] | ['desktopId'] | ['path'];
}
export interface ExtensionContributions {
  apiVersion: 1;
  /** A package-local, self-contained Python file, never loaded as shell code. */
  worker: string;
  hooks?: { 'spotlight.result'?: ExtensionAction[] };
  background?: { title: string; intervalSeconds: number };
}
export interface HeadlessExtensionManifest {
  kind: 'extension'; id: string; name: string; version: string; apiVersion: 1;
  contributes: ExtensionContributions;
}
export type ExtensionEvent = { apiVersion: 1; event: 'background.tick' } | {
  apiVersion: 1; event: 'spotlight.result'; actionId: string;
  context: { kind: 'app'; desktopId?: string } | { kind: 'file'; path?: string };
};
export interface WidgetManifest {
  kind?: 'widget';
  contributes?: ExtensionContributions;
  id: string; name: string; version: string; apiVersion: 1;
  entry: string; controller?: string; allowedSlots: WidgetSlot[];
  /** If omitted, sections are derived from allowedSlots. */
  pentads?: WidgetZone[];
  /**
   * The cell sizes the widget draws on the island panel, its default first. Needs `island-panel`
   * in allowedSlots; a widget there without it draws at M. Hosts older than this key ignore it.
   */
  cardSizes?: CardSize[];
  defaults?: Record<string, SettingValue>; settingsFields?: SettingsField[];
  tool?: ToolMetadata;
  /** Result sources the widget adds to Spotlight. Hosts older than this key ignore it. */
  spotlight?: SpotlightMetadata;
  /**
   * Programs the widget runs, looked up on PATH. The host shows what is missing and offers to install
   * the packages after the user confirms; it never installs by itself. Hosts older than this key ignore it.
   */
  requires?: WidgetRequirement[];
  /**
   * Capabilities the widget may call through `services.capabilities`: unique dotted names, at most 16.
   * A call to an undeclared capability fails with `denied`. Hosts older than this key ignore it.
   */
  capabilities?: string[];
  /** Secret-store references only; never secret values. */
  credentials?: Record<string, `secret://${string}`>;
}
export interface WidgetRequirement {
  /** A program name looked up on PATH, such as "yt-dlp". No directories. */
  command: string;
  /** The Arch package that provides it. Without one the host only names the program. */
  package?: string;
  /** The widget works without it, except for what `purpose` says. Default false. */
  optional?: boolean;
  /** What the program is for, in English, at most 80 characters; translated by the widget's catalog. */
  purpose?: string;
}
export interface SpotlightMetadata {
  protocolVersion: 1;
  sources: SpotlightSource[];
}
/**
 * A list command Spotlight runs (argv, no shell; "./name" is inside the widget's folder, which is also
 * its working directory). It prints a JSON array of `SpotlightItem`, an object with `items`, or one
 * item per line, within 5 seconds and 4 MiB. Spotlight filters and ranks the items itself, unless
 * the source sets `query`.
 */
export interface SpotlightSource {
  id: string;
  title: string;
  list: string[];
  /** Typing the keyword and a space lists this source alone. */
  keyword?: string;
  /** How long a listing stays fresh; 0 lists again on every open. Default 60. */
  cacheSeconds?: number;
  /** Items answer only in the ">" command mode. */
  commands?: boolean;
  /** Items join the general search; false keeps them behind the keyword. Default true. */
  global?: boolean;
  /**
   * The source answers what is typed: `list` runs again with the text after the keyword as its last
   * argument, and its items are shown in the order printed. Needs `keyword`; not with `commands`.
   */
  query?: boolean;
  /** An icon theme name or "./file.svg" in the widget's folder. */
  icon?: string;
}
export interface SpotlightItem {
  id?: string;
  title: string;
  subtitle?: string;
  /** An icon theme name, "./file.svg", or an absolute path to a PNG, JPEG or WebP shown in colour. */
  icon?: string;
  /** An absolute path to a PNG, JPEG or WebP that fills the preview pane, such as a game's header art. */
  image?: string;
  keywords?: string[];
  /** The first action is what Enter does; Tab lists the others. */
  actions: SpotlightItemAction[];
}
export type SpotlightItemAction = { label: string } & (
  | { run: string[] }
  | { terminal: string[] }
  | { open: string }
  | { copy: string }
);
export interface ToolMetadata {
  protocolVersion: 1;
  category: string;
  keywords: string[];
  accepts: string[];
  produces: string[];
  execution: 'local' | 'network' | 'ai';
  multiple: boolean;
  maxItems: number;
  maxBytes: number;
}
export interface ToolInputItem {
  readonly kind: 'text' | 'url' | 'file' | 'image' | 'json' | 'color';
  readonly mimeType: string;
  readonly compatibleTypes?: readonly string[];
  readonly value?: string;
  readonly uri?: string;
  readonly name?: string;
  readonly sizeBytes?: number;
}
export type ToolInputChoice = '' | 'replace' | 'append';
export interface ToolInputHandler {
  acceptInput(items: readonly ToolInputItem[], choice: ToolInputChoice): boolean;
  readonly canAppendInput?: boolean;
}
export interface ToolWorkspaceService {
  draftFor(id: string): string;
  setDraft(id: string, value: string): void;
  receive(items: readonly ToolInputItem[], compatibleIds: readonly string[], targetId?: string): void;
}
export interface MediaTrack {
  readonly trackId: string;
  readonly playerId: string;
  readonly sourceId: string;
  readonly positionMicros: number;
  readonly lengthMicros: number;
  readonly capabilities: Readonly<Record<string, boolean>>;
}
export interface MediaService {
  readonly state: State<MediaTrack>;
  readonly [command: string]: unknown;
}
/** One playback stream; a single application may expose multiple streams. */
export interface AudioStream {
  /** Lifetime token; numeric PipeWire IDs alone may be recycled. */
  readonly id: string;
  readonly nodeId: string;
  readonly appName: string;
  readonly label: string;
  readonly mediaName: string;
  readonly icon: string;
  readonly volume: number;
  readonly muted: boolean;
  readonly pendingVolume: boolean;
  readonly pendingMute: boolean;
  readonly requestedVolume: number;
}
export interface AudioMixerService {
  readonly state: State<{ readonly streams: readonly AudioStream[] }>;
  retainMixer(consumerId: string): void;
  releaseMixer(consumerId: string): void;
  setStreamVolume(id: string, value: number): string;
  toggleStreamMute(id: string): string;
}
/** Where a capability call runs. Reported before any data leaves the widget. */
export interface Disclosure {
  readonly execution: 'local' | 'remote';
  /** Display name of the provider, `pentad` for built-in local operations, `translate-shell` for the translation helper. */
  readonly provider: string;
  /** Host (and port) the data is sent to; empty when no single host applies. */
  readonly host: string;
  /** Model name; empty for operations that use no model. */
  readonly model: string;
}
export interface Availability {
  readonly available: boolean;
  /**
   * Set when unavailable: a `Result` reason (`denied`, `unsupported`, `preview`, `safe-mode`, `service-missing`)
   * or a registry reason such as `not-configured` or `unknown-provider`.
   */
  readonly reason?: string;
  /** Present whenever a route is known, including a route that was refused for lack of remote consent. */
  readonly disclosure?: Disclosure;
}
/** `images` are `file:///` URIs, allowed on `user` messages only; any image routes the call to the `vision` role. */
export interface ChatMessage {
  role: 'system' | 'user' | 'assistant';
  content: string;
  images?: string[];
}
/** The v1 capabilities: input accepted by `call` and the `value` of a successful result. */
export interface CapabilityMap {
  /** At most 100 messages of at most 16 KiB each. Streams `partial(requestId, { text })`. */
  'llm.chat': { input: { messages: ChatMessage[]; temperature?: number; maxTokens?: number }; value: { text: string } };
  /** 1 to 64 strings of at most 16 KiB each. */
  'text.embed': { input: { input: string[] }; value: { vectors: number[][]; dims: number } };
  /** `target` and `source` are language tags such as `de` or `zh-CN`; `text` is at most 64 KiB. */
  'text.translate': { input: { text: string; target: string; source?: string }; value: { text: string } };
  /** `uri` is a `file:///` URI; `language` is tesseract codes joined by `+`; `psm` is 0–13. */
  'image.ocr': { input: { uri: string; language?: string; psm?: number; filterInstalled?: boolean }; value: { text: string } };
  /** Text codes remain strings; non-UTF-8 payloads are explicit and never copied as text. */
  'image.barcode': { input: { uri: string }; value: {
    codes: { type: string; text: string; bounds?: [number, number, number, number] }[];
    binaryCodes?: { type: string; encoding: 'base64'; dataBase64: string; bounds?: [number, number, number, number] }[];
  } };
  'pdf.text': { input: { uri: string }; value: { text: string } };
}
export type CapabilityName = keyof CapabilityMap;
export interface CapabilityOptions {
  /**
   * Optional and ignored: the host fixes `services.capabilities` to the instance that received it.
   * Accepted so widgets written against the first draft of this API keep working.
   */
  instanceId?: string;
  /** `llm.chat` only: `chat` (default) or `fast`. */
  role?: 'chat' | 'fast';
  [key: string]: unknown;
}
/** `cached` is true when a deterministic local operation was answered from the result cache. */
export type CapabilityResult<T = unknown> = { readonly ok: true; readonly value: T; readonly cached: boolean } | Failure;
/** The first `progress` of every call, emitted before any data leaves. */
export interface CapabilityStarted { readonly stage: 'started'; readonly disclosure: Disclosure; }
/**
 * Shared capabilities backed by the user's model registry and Pentad's local tools.
 * Each view and controller gets its own object, bound by the host to that instance and its manifest:
 * calls are always made as the widget itself, and the signals arrive only for its own requests.
 * Signals: `progress(requestId, data)`, `partial(requestId, chunk)`, `commandFinished(requestId, result: CapabilityResult)`.
 * A well-formed name outside `CapabilityName` is reported `unsupported`; invalid input is `invalid-input` with a message that names the field.
 */
export interface CapabilitiesService {
  readonly state: State<{ readonly worker: 'idle' | 'starting' | 'ready' | 'crash-loop' }>;
  available(name: string, options?: CapabilityOptions): Availability;
  /** Earlier form; `instanceId` is ignored. */
  available(name: string, instanceId: string, options?: CapabilityOptions): Availability;
  /** Returns a request ID; the outcome arrives through `commandFinished`. */
  call<N extends CapabilityName>(name: N, input: CapabilityMap[N]['input'], options?: CapabilityOptions): string;
  call(name: string, input: object, options?: CapabilityOptions): string;
  /** The call still finishes, with reason `cancelled`. Unknown, finished and other widgets' IDs are ignored. */
  cancel(requestId: string): void;
  /**
   * Loads the local model behind a capability before Run, so the first answer comes faster.
   * Authorized like a call; a no-op (`warming: false`) for remote providers and local tools.
   */
  warm(name: string, options?: CapabilityOptions): { readonly ok: true; readonly warming: boolean } | Failure;
  /** Earlier form; `instanceId` is ignored. */
  warm(name: string, instanceId: string, options?: CapabilityOptions): { readonly ok: true; readonly warming: boolean } | Failure;
}
/**
 * The complete `services` object an external widget receives: the host gives it these members and nothing else.
 * Other members of the runtime's service container are host-internal and are `undefined` for external widgets
 * (built-in widgets also receive them). An API boundary, not a sandbox: see "Isolation (TODO)" in README.md.
 */
export interface WidgetServices {
  readonly apiVersion: '1';
  readonly preview: boolean;
  readonly safeMode: boolean;
  /**
   * Translates English `source` into the interface language, or returns it unchanged when there is no
   * translation. `{name}` placeholders are filled from `args`; `args.context` picks a translation for one meaning.
   * An external widget's own `catalogs/<code>.json` is asked first, then the interface catalog.
   */
  text(source: string, args?: { context?: string; [name: string]: unknown }): string;
  /**
   * Picks the plural form for `count` in the interface language: `one` and `other` are the English
   * forms, such as `'{count} file'` and `'{count} files'`. `{count}` is filled in.
   */
  plural(count: number, one: string, other: string, args?: { context?: string; [name: string]: unknown }): string;
  readonly audio: AudioMixerService;
  readonly media: MediaService;
  readonly toolWorkspace: ToolWorkspaceService;
  /** Absent on hosts that predate capabilities; guard with `services.capabilities &&`. Bound to this instance. */
  readonly capabilities: CapabilitiesService;
}
export interface WidgetControllerProps {
  readonly instanceId: string;
  readonly settings: Readonly<Record<string, unknown>>;
  readonly services: Readonly<WidgetServices>;
}
export interface WidgetViewProps {
  readonly instanceId: string;
  readonly context: Context;
  readonly settings: Readonly<Record<string, unknown>>;
  readonly services: Readonly<WidgetServices>;
  /** Null when no controller is declared or while it is loading. */
  readonly controller: Readonly<Record<string, unknown>> | null;
}
/** QML service adapters emit commandFinished(requestId, result) after each request. */
export interface CommandCompletion { readonly requestId: string; readonly result: Result; }
