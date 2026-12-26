// The left panel is fixed: the AI chat, the tools and the Stash. No widget is drawn in it, whatever
// the layout document says; a placement of a tool only keeps that tool's settings (the chat's model).

// The placement that holds the settings of an open tool: one that is on, else any.
export function toolPlacement(widgets, moduleId) {
  if (!Array.isArray(widgets) || !moduleId) return null;
  const own = widgets.filter(placement => placement && placement.moduleId === moduleId);
  return own.find(placement => placement.enabled === true) || own[0] || null;
}
