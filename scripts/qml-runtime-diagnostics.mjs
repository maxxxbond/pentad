const quickshellLocation = /WARN scene: QML [^\r\n]+ at @[^\r\n]+\.qml\[\d+:\d+\]: /;
const qtLocation = /(?:file:\/\/\/|qrc:\/)[^\r\n]+\.qml:\d+:\d+: (?:QML [^\r\n]+: )?/;
const typeName = /[A-Za-z_]\w*(?:::[A-Za-z_]\w*)*/.source;
const typeTarget = typeName + '(?:<' + typeName + '\\*?>)?\\*?';
const propertyTarget = /"[A-Za-z_$][\w.$]*"/.source;
const assignment = 'Unable to assign \\[undefined\\] to (?:' + propertyTarget + '|' + typeTarget + ')';

// Match a complete diagnostic line, with or without Qt's source location.
// Informational quotations and structured assertion detail are not warnings.
export const undefinedQmlAssignment = new RegExp(
  '(?:^|\\n)[ \\t]*(?:' + quickshellLocation.source + '|' + qtLocation.source + ')?' + assignment + '[ \\t]*(?=\\r?\\n|\\r?$)',
);
