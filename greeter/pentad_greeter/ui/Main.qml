pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtQuick.Effects

ApplicationWindow {
    id: win
    required property var controller
    required property bool previewMode
    required property string fontFamilyName
    width: 1280
    height: 800
    visible: true
    visibility: win.previewMode ? Window.Windowed : Window.FullScreen
    flags: win.previewMode ? Qt.Window : Qt.FramelessWindowHint | Qt.Window
    color: win.controller.palette.surface
    title: "Pentad Greeter"
    onClosing: (close) => { if (!win.previewMode && win.controller.state !== "started") close.accepted = false }
    readonly property var p: win.controller.palette
    property date now: new Date()
    property bool keyboardOpen: false
    property bool keyboardPreferred:false
    property string virtualLayout: win.controller.physicalCode === "de" ? "de" : "us"
    property bool virtualShift: false
    property bool virtualSymbols: false
    property string pendingPower: ""
    onPendingPowerChanged:if(pendingPower!=="")Qt.callLater(()=>powerCancel.forceActiveFocus())
    readonly property bool waiting: ["waiting","starting","cancelling","disconnected"].indexOf(win.controller.state) >= 0
    readonly property bool prompt: win.controller.state === "secret" || win.controller.state === "visible"
    readonly property bool information: win.controller.state === "info" || win.controller.state === "error_message"
    readonly property bool selectable: win.controller.state === "idle"
    readonly property bool canCancel: ["waiting","secret","visible","info","error_message"].indexOf(win.controller.state) >= 0
    function toggleKeyboard() {
        if(win.controller.state==="idle"){
            win.keyboardPreferred=!win.keyboardPreferred
            win.keyboardOpen=win.keyboardPreferred
        }else if(win.prompt){
            win.keyboardOpen=!win.keyboardOpen
            win.keyboardPreferred=win.keyboardOpen
            credential.forceActiveFocus()
        }
    }
    function submit() {
        if(win.pendingPower!=="")return
        if (win.prompt) {
            if (credential.text.length === 0 && !win.controller.allowEmpty) return
            const answer = credential.text
            credential.clear()
            win.controller.answer(answer,win.controller.serial)
        } else if (win.information) {
            win.controller.acknowledge(win.controller.serial)
        } else if (win.controller.state === "idle") {
            win.controller.begin()
        }
    }
    function keyRows(layout,shift,symbols) {
        if(symbols) return ["@ € £ $ ¢ ¥ § ° ± × ÷","{ } [ ] ( ) < > | ~","_ + - = * / \\ : ; ! ?","# % & ^ ' \" ` ´ ä ö ü"]
        if (layout === "de") return shift
            ? ["! \" § $ % & / ( ) = ? `","Q W E R T Z U I O P Ü *","A S D F G H J K L Ö Ä '","Y X C V B N M ; : _ >"]
            : ["1 2 3 4 5 6 7 8 9 0 ß ´","q w e r t z u i o p ü +","a s d f g h j k l ö ä #","y x c v b n m , . - <"]
        return shift
            ? ["! @ # $ % ^ & * ( ) _ +","Q W E R T Y U I O P { }","A S D F G H J K L : \" |","Z X C V B N M < > ? ~"]
            : ["1 2 3 4 5 6 7 8 9 0 - =","q w e r t y u i o p [ ]","a s d f g h j k l ; ' \\","z x c v b n m , . / `"]
    }
    function appendVirtual(value) {
        if (!win.prompt || credential.length >= credential.maximumLength) return
        credential.insert(credential.cursorPosition,value)
        credential.forceActiveFocus()
    }

    LockMetrics { id:m }
    readonly property color surfaceColor:p.surface
    readonly property color cardColor:p.card
    readonly property bool greeterLight: Qt.color(p.surface).r*.2126+Qt.color(p.surface).g*.7152+Qt.color(p.surface).b*.0722>.55
    readonly property bool compact: win.keyboardOpen && win.prompt || win.height<560
    readonly property real stageScale: compact?1:Math.min(1,win.height/900)
    readonly property string layoutText:win.controller.physicalLayout
    readonly property int fieldWidth:Math.min(m.passwordWidth,Math.max(160,width-2*m.space4))
    readonly property string noticeText: win.controller.notice!=="" ? win.controller.notice
        : win.controller.caps==="on"?"Caps Lock is on"
        : win.controller.num==="on"?"Num Lock is on":""
    function icon(name,ink) {
        const color=String(Qt.color(ink));
        return "image://lock-icon/"+name+"/"+color.slice(-6)
    }
    function iconLogo() {
        return win.icon(win.greeterLight?"logo-dark":"logo",win.p.accent)
    }
    Timer { interval:1000;repeat:true;running:true;onTriggered:win.now=new Date() }

    // Same visual structure as LockSurface: quarter-size backdrop, tint, floating
    // clock and single entry capsule, plus the bottom session/status dock.
    Image {
        id:wallpaper
        anchors.fill:parent
        source:win.controller.wallpaper
        fillMode:win.controller.wallpaperFill==="fit"?Image.PreserveAspectFit:win.controller.wallpaperFill==="stretch"?Image.Stretch:win.controller.wallpaperFill==="tile"?Image.Tile:win.controller.wallpaperFill==="center"?Image.Pad:Image.PreserveAspectCrop
        asynchronous:true;cache:false
        sourceSize:win.controller.blur>0?Qt.size(Math.ceil(win.width/4),Math.ceil(win.height/4)):Qt.size(Math.min(1920,win.width),Math.min(1080,win.height))
        visible:status===Image.Ready
    }
    MultiEffect {
        anchors.fill:wallpaper
        visible:wallpaper.status===Image.Ready&&win.controller.blur>0
        source:wallpaper
        blurEnabled:visible;blur:win.controller.blur;blurMax:64
    }
    Rectangle {anchors.fill:parent;color:win.p.surface;opacity:wallpaper.status===Image.Ready?win.controller.tint:0}

    component L: Text {
        color:win.p.ink;textFormat:Text.PlainText
        font.family:win.fontFamilyName;font.pixelSize:m.body
        wrapMode:Text.NoWrap
    }
    component Face: Item {
        width:m.disc;height:m.disc
        Rectangle {anchors.fill:parent;radius:width/2;color:win.p.card}
        Image {
            anchors.centerIn:parent;width:24;height:24
            source:win.iconLogo();visible:win.controller.avatar===""
        }
        Image {anchors.fill:parent;source:win.controller.avatar;visible:win.controller.avatar!==""}
    }
    component ActionButton: Button {
        id:b
        property bool primary:false
        property bool quiet:false
        property bool keycap:false
        property string symbol:""
        property string hint:""
        property int controlHeight:m.controlMedium
        property color foreground:primary?win.p.accentInk:win.p.ink
        implicitHeight:controlHeight
        implicitWidth:symbol!==""?height:Math.max(height,label.implicitWidth+2*m.space3)
        font.family:win.fontFamilyName;font.pixelSize:m.body;font.weight:Font.Medium
        Accessible.name:hint!==""?hint:text
        contentItem:Item {
            Image {anchors.centerIn:parent;width:m.title;height:m.title;source:b.symbol===""?"":win.icon(b.symbol,b.foreground);visible:b.symbol!=="";opacity:b.enabled?1:.45}
            L {id:label;anchors.fill:parent;visible:b.symbol==="";text:b.text;font:b.font;color:b.foreground;opacity:b.enabled?1:.45;horizontalAlignment:Text.AlignHCenter;verticalAlignment:Text.AlignVCenter;elide:Text.ElideRight}
        }
        background:Rectangle {
            radius:b.keycap?m.space2:height/2
            color:b.primary&&b.enabled?win.p.accent:b.quiet?(b.hovered||b.activeFocus?win.p.card:"transparent"):b.hovered||b.activeFocus?Qt.lighter(win.p.card,win.greeterLight?1.03:1.16):win.p.card
            opacity:b.down?.8:1
        }
        ToolTip.visible:hint!==""&&(hovered||visualFocus)&&enabled
        ToolTip.text:hint
        ToolTip.delay:350
    }
    component Selector: ComboBox {
        id:box
        property string selectedId
        property string accessibleTitle
        property bool userSelector:false
        textRole:"label";valueRole:"id";Accessible.name:accessibleTitle
        padding:0;leftPadding:0;rightPadding:0;topPadding:0;bottomPadding:0
        implicitHeight:userSelector?m.passwordHeight:m.controlMedium
        font.family:win.fontFamilyName;font.pixelSize:userSelector?m.section:m.body
        currentIndex:{
            for(let i=0;i<model.length;i++)if(model[i].id===selectedId)return i
            return -1
        }
        delegate:ItemDelegate {
            id:row
            required property int index
            required property var modelData
            width:box.popup.width
            contentItem:Column {
                spacing:m.space1
                L {text:row.modelData.label;width:box.popup.width-2*m.space4;elide:Text.ElideRight}
                L {text:row.modelData.sub||"";visible:text!=="";color:win.p.muted;font.pixelSize:m.caption}
            }
            highlighted:box.highlightedIndex===index
            background:Rectangle {radius:m.space2;color:row.highlighted?Qt.lighter(win.p.card,win.greeterLight?1.03:1.16):"transparent"}
        }
        indicator:Image {
            visible:box.enabled&&box.model.length>1
            width:16;height:16;x:box.width-width-m.space2;anchors.verticalCenter:parent.verticalCenter
            source:win.icon("submit",win.p.muted);rotation:90
        }
        contentItem:Item {
            Row {
                anchors.verticalCenter:parent.verticalCenter
                x:box.userSelector?0:m.space2
                width:parent.width-(box.userSelector?(box.indicator.visible?24:0):24)
                spacing:m.space3
                Face {visible:box.userSelector}
                L {
                    anchors.verticalCenter:parent.verticalCenter
                    width:parent.width-(box.userSelector?m.disc+m.space3:0)
                    text:box.displayText||"—";font.family:win.fontFamilyName;font.pixelSize:box.userSelector?m.section:m.body;font.weight:box.userSelector?Font.DemiBold:Font.Normal
                    elide:Text.ElideRight
                }
            }
        }
        background:Rectangle {radius:height/2;color:box.enabled&&(box.hovered||box.visualFocus)?win.p.card:"transparent"}
        popup:Popup {
            y:box.userSelector?box.height+m.space2:-height-m.space2
            width:Math.max(box.width,160);padding:m.space1
            implicitHeight:Math.min(contentItem.implicitHeight+2*m.space1,250)
            contentItem:ListView {clip:true;implicitHeight:contentHeight;model:box.popup.visible?box.delegateModel:null;currentIndex:box.highlightedIndex}
            background:Rectangle {radius:m.popover;color:win.p.card}
        }
    }

    Flickable {
        id:scroll
        anchors.fill:parent
        anchors.bottomMargin:m.controlLarge+m.space6+m.space2
        contentWidth:width
        contentHeight:Math.max(height,stage.y+stage.height*win.stageScale+m.space4)
        clip:true
        boundsBehavior:Flickable.StopAtBounds
        Item {
            id:stage
            width:Math.min(win.width-2*m.space4,win.keyboardOpen&&win.prompt?660:Math.max(win.fieldWidth,368))
            height:body.implicitHeight
            scale:win.stageScale
            transformOrigin:Item.Top
            x:Math.round((scroll.width-width)/2)
            y:win.compact?Math.max(m.space2,Math.round((scroll.height-height)/2))
                :Math.max(m.space4,Math.round(win.height/2+(win.height*.42-clock.implicitHeight-m.space6/2-win.height/2)*win.stageScale))
            Column {
                id:body
                width:stage.width
                spacing:win.compact?m.space3:m.space6*2
                LockClock {
                    id:clock
                    anchors.horizontalCenter:parent.horizontalCenter
                    now:win.now;family:win.fontFamilyName;ink:win.p.ink;muted:win.p.muted
                    visible:!(win.keyboardOpen&&win.prompt&&win.height<600)
                    pixelSize:win.compact?Math.min(win.controller.clockSize,win.height<560?48:64):win.controller.clockSize
                    localeName:win.controller.localeName;clock24h:win.controller.clock24h
                    showDate:win.controller.showDate
                }
                Column {
                    id:entry
                    width:win.fieldWidth
                    anchors.horizontalCenter:parent.horizontalCenter
                    spacing:m.space2
                    // Same 52 px borderless account/credential capsule as LockPasswordField.
                    TextMetrics {
                        id:identityMeasure
                        text:win.controller.userLabel
                        font.family:win.fontFamilyName;font.pixelSize:m.section;font.weight:Font.DemiBold
                    }
                    Rectangle {
                        id:accountCapsule
                        width:Math.min(parent.width,Math.max(188,24+m.disc+m.space3+Math.ceil(identityMeasure.advanceWidth)
                            +(win.controller.userChoices.length>1?24:8)+(idleAction.visible?m.disc+m.space1:0)))
                        height:m.passwordHeight
                        anchors.horizontalCenter:parent.horizontalCenter
                        radius:height/2;color:win.p.surface
                        visible:win.controller.state==="idle"||win.controller.state==="disconnected"
                        RowLayout {
                            anchors.fill:parent;anchors.margins:6;spacing:m.space1
                            Selector {
                                objectName:"account-select"
                                userSelector:true
                                Layout.fillWidth:true;Layout.fillHeight:true
                                accessibleTitle:"User";selectedId:win.controller.userId;model:win.controller.userChoices
                                enabled:win.selectable&&win.controller.userChoices.length>1
                                onActivated:index=>win.controller.selectUser(model[index].id)
                            }
                            ActionButton {
                                id:idleAction
                                objectName: visible ? "greeter-main-action" : "greeter-inactive-action"
                                visible:win.controller.state==="idle"
                                controlHeight:m.disc;symbol:"submit";hint:"Sign in"
                                enabled:win.controller.usable
                                onClicked:win.submit()
                            }
                        }
                    }

                    Rectangle {
                        id:credentialCapsule
                        width:parent.width;height:m.passwordHeight;radius:height/2;color:win.p.surface
                        visible:win.prompt || win.information || win.waiting&&win.controller.state!=="disconnected" || win.controller.state==="started"
                        Face {id:lead;anchors.left:parent.left;anchors.leftMargin:6;anchors.verticalCenter:parent.verticalCenter}
                        TextInput {
                            id:credential
                            objectName:"greeter-credential"
                            width:1;height:1;opacity:0
                            x:m.space4;y:m.space4
                            visible:win.prompt
                            enabled:win.prompt
                            maximumLength:1024
                            echoMode:win.controller.state==="secret"?TextInput.Password:TextInput.Normal
                            font.family:win.fontFamilyName;font.pixelSize:m.section
                            inputMethodHints:Qt.ImhSensitiveData|Qt.ImhNoPredictiveText|Qt.ImhNoAutoUppercase|(win.controller.state==="secret"?Qt.ImhHiddenText:Qt.ImhNone)
                            selectByMouse:false
                            activeFocusOnTab:true
                            Accessible.name:"Authentication response";Accessible.role:Accessible.EditableText;Accessible.passwordEdit:win.controller.state==="secret"
                            Keys.onPressed:event=>{
                                if(event.matches(StandardKey.Paste)||event.matches(StandardKey.Copy)||event.matches(StandardKey.Cut))event.accepted=true
                                if(event.key===Qt.Key_Return||event.key===Qt.Key_Enter){event.accepted=true;win.submit()}
                            }
                        }
                        Item {
                            id:answerArea
                            anchors.left:lead.right;anchors.leftMargin:m.space3
                            anchors.right:send.left;anchors.rightMargin:m.space2
                            anchors.top:parent.top;anchors.bottom:parent.bottom;clip:true
                            readonly property int capacity:Math.max(1,Math.floor(width/(m.dotSize+m.dotGap)))
                            Row {
                                anchors.verticalCenter:parent.verticalCenter
                                visible:win.controller.state==="secret"&&credential.length>0
                                spacing:m.dotGap
                                Repeater {
                                    model:Math.min(credential.length,answerArea.capacity)
                                    Rectangle {width:Math.round(m.dotSize*.75);height:width;radius:width/2;color:win.p.ink}
                                }
                            }
                            L {
                                anchors.verticalCenter:parent.verticalCenter;width:parent.width
                                visible:credential.length===0||win.controller.state==="visible"
                                font.pixelSize:m.section;elide:Text.ElideRight
                                color:credential.length>0?win.p.ink:win.p.muted
                                text:credential.length>0&&win.controller.state==="visible"?credential.text:
                                    win.prompt?(win.controller.question||"Password"):
                                    win.information?(win.controller.question||"Continue"):
                                    win.controller.state==="starting"?"Opening session…":win.controller.state==="cancelling"?"Cancelling…":win.controller.state==="started"?"Starting session":"Waiting…"
                            }
                            TapHandler {onTapped:if(win.prompt)credential.forceActiveFocus()}
                        }
                        ActionButton {
                            id:send;objectName: visible ? "greeter-main-action" : "greeter-inactive-action"
                            anchors.right:parent.right;anchors.rightMargin:6;anchors.verticalCenter:parent.verticalCenter
                            controlHeight:m.disc;symbol:"submit";hint:win.prompt?"Sign in":"Continue"
                            enabled:!win.waiting&&win.controller.state!=="started"&&(!win.prompt||credential.length>0||win.controller.allowEmpty)
                            onClicked:win.submit()
                        }
                    }

                    L {
                        width:parent.width
                        visible:(win.prompt||win.information)&&(win.controller.question.length>36||win.controller.question.indexOf("\n")>=0||win.information)
                        text:win.controller.question
                        horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap
                        font.pixelSize:m.caption;color:win.p.muted
                    }
                    L {
                        width:parent.width
                        visible:win.noticeText!==""||win.controller.state==="fatal"||!win.controller.usable
                        text:win.noticeText||"No supported local user or desktop session"
                        horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap
                        font.pixelSize:m.caption
                        color:win.controller.notice!==""?win.p.error:win.p.muted
                        Accessible.role:Accessible.AlertMessage
                    }
                    L {
                        width:parent.width;visible:win.controller.state==="fatal"||!win.controller.usable
                        text:"Recovery console · Ctrl+Alt+F3";horizontalAlignment:Text.AlignHCenter;wrapMode:Text.Wrap
                        font.pixelSize:m.caption;color:win.p.muted
                    }
                    ActionButton {
                        objectName:"greeter-cancel"
                        visible:win.canCancel;anchors.horizontalCenter:parent.horizontalCenter
                        text:"Cancel";quiet:true
                        onClicked:{credential.clear();win.controller.cancel()}
                    }
                }
                Rectangle {
                    id:keyboard
                    width:parent.width
                    radius:win.controller.cardRadius;color:win.p.surface
                    visible:win.keyboardOpen&&win.prompt
                    implicitHeight:keyDeck.implicitHeight+2*m.space3
                    Column {
                        id:keyDeck;x:m.space3;y:m.space3;width:parent.width-2*m.space3;spacing:m.space1
                        RowLayout {
                            width:parent.width
                            L {Layout.fillWidth:true;text:"On-screen keyboard · US/DE";font.pixelSize:m.caption;color:win.p.muted}
                            ActionButton {implicitWidth:54;controlHeight:m.controlSmall;text:"US";primary:win.virtualLayout==="us";onClicked:win.virtualLayout="us"}
                            ActionButton {implicitWidth:54;controlHeight:m.controlSmall;text:"DE";primary:win.virtualLayout==="de";onClicked:win.virtualLayout="de"}
                        }
                        Repeater {
                            model:win.keyRows(win.virtualLayout,win.virtualShift,win.virtualSymbols)
                            delegate:RowLayout {
                                id:keyRow;required property string modelData
                                width:keyDeck.width;spacing:m.space1
                                Repeater {
                                    model:keyRow.modelData.split(" ")
                                    delegate:ActionButton {
                                        required property string modelData
                                        objectName:"virtual-key-"+modelData
                                        Layout.fillWidth:true;Layout.minimumWidth:16;Layout.preferredWidth:38
                                        implicitWidth:28;controlHeight:32;text:modelData;keycap:true
                                        onClicked:win.appendVirtual(modelData)
                                    }
                                }
                            }
                        }
                        RowLayout {
                            width:parent.width;spacing:m.space1
                            ActionButton {text:"Shift";primary:win.virtualShift;onClicked:{win.virtualSymbols=false;win.virtualShift=!win.virtualShift}}
                            ActionButton {text:"123 / @";primary:win.virtualSymbols;onClicked:win.virtualSymbols=!win.virtualSymbols}
                            ActionButton {Layout.fillWidth:true;text:"Space";onClicked:win.appendVirtual(" ")}
                            ActionButton {text:"⌫";Accessible.name:"Backspace";onClicked:{if(credential.cursorPosition>0){const pos=credential.cursorPosition;credential.remove(pos-1,pos)}credential.forceActiveFocus()}}
                        }
                    }
                }
            }
        }
    }

    Rectangle {
        id:dock
        anchors.horizontalCenter:parent.horizontalCenter
        anchors.bottom:parent.bottom;anchors.bottomMargin:m.space6
        width:Math.min(win.width-2*m.space4,dockRow.implicitWidth+2*m.capsulePadding)
        height:m.controlLarge;radius:height/2;color:win.p.surface
        Flickable {
            anchors.fill:parent;anchors.margins:m.capsulePadding
            contentWidth:dockRow.implicitWidth;contentHeight:height
            clip:true
            RowLayout {
                id:dockRow
                anchors.verticalCenter:parent.verticalCenter
                spacing:m.capsulePadding
                Selector {
                    objectName:"session-select"
                    implicitWidth:Math.max(100,displayText.length*8+32)
                    accessibleTitle:"Desktop session";selectedId:win.controller.sessionId;model:win.controller.sessionChoices
                    enabled:win.selectable&&win.controller.sessionChoices.length>1
                    visible:win.controller.state==="idle"&&win.controller.usable
                    onActivated:index=>win.controller.selectSession(model[index].id)
                }
                Rectangle {visible:win.controller.state==="idle";width:1;height:m.space4;color:win.p.card}
                L {
                    objectName:"configured-keyboard-layout"
                    Layout.alignment:Qt.AlignVCenter
                    leftPadding:m.space2;rightPadding:m.space2
                    text:win.layoutText;font.weight:Font.DemiBold
                    Accessible.name:"Keyboard layout configured: "+win.controller.physicalLayout
                    HoverHandler {id:layoutHover}
                    ToolTip.visible:layoutHover.hovered
                    ToolTip.delay:350
                    ToolTip.text:"Configured physical layout: "+win.controller.physicalLayout
                        +" · Active layout is not independently reported · Caps "+win.controller.caps+" · Num "+win.controller.num
                }
                ActionButton {
                    objectName:"toggle-screen-keyboard"
                    visible:win.prompt||win.controller.state==="idle"
                    controlHeight:m.controlLarge-2*m.capsulePadding
                    quiet:true;primary:win.keyboardPreferred;symbol:"keyboard"
                    hint:win.keyboardPreferred?"Hide on-screen keyboard":"Use on-screen keyboard (US/DE)"
                    onClicked:win.toggleKeyboard()
                }
                Rectangle {visible:win.selectable;width:1;height:m.space4;color:win.p.card}
                ActionButton {
                    visible:win.selectable;controlHeight:m.controlLarge-2*m.capsulePadding
                    quiet:true;symbol:"theme";hint:"Change color scheme"
                    onClicked:{const i=win.controller.schemes.indexOf(win.controller.scheme);win.controller.selectScheme(win.controller.schemes[(i+1)%win.controller.schemes.length])}
                }
                Repeater {
                    model:win.controller.powerActions
                    delegate:ActionButton {
                        required property string modelData
                        enabled:win.selectable;quiet:true;controlHeight:m.controlLarge-2*m.capsulePadding
                        symbol:modelData==="poweroff"?"power":modelData==="reboot"?"restart":"sleep"
                        hint:modelData==="poweroff"?"Shut down":modelData==="reboot"?"Restart":"Sleep"
                        onClicked:win.pendingPower=modelData
                    }
                }
            }
        }
    }
    L {
        visible:win.previewMode
        anchors.left:parent.left;anchors.leftMargin:m.space4;anchors.bottom:parent.bottom;anchors.bottomMargin:m.space3
        text:"PREVIEW · synthetic login";font.pixelSize:m.caption;color:win.p.muted;opacity:.72
    }
    MouseArea {
        anchors.fill:parent;visible:win.pendingPower!=="";z:10
        onClicked:win.pendingPower=""
    }
    Rectangle {
        visible:win.pendingPower!=="";z:11
        anchors.bottom:dock.top;anchors.bottomMargin:m.space2;anchors.horizontalCenter:parent.horizontalCenter
        width:Math.min(win.width-2*m.space4,m.passwordWidth);height:powerBody.implicitHeight+2*m.space4
        radius:win.controller.cardRadius;color:win.p.card
        Column {
            id:powerBody;anchors.centerIn:parent;width:parent.width-2*m.space4;spacing:m.space2
            L {
                width:parent.width;wrapMode:Text.Wrap;horizontalAlignment:Text.AlignHCenter
                text:win.pendingPower==="poweroff"?"Shut down?":win.pendingPower==="reboot"?"Restart?":"Sleep?"
                font.pixelSize:m.section
            }
            RowLayout {
                width:parent.width;spacing:m.space2
                ActionButton {id:powerCancel;Layout.fillWidth:true;text:"Cancel";KeyNavigation.tab:powerConfirm;KeyNavigation.backtab:powerConfirm;onClicked:win.pendingPower=""}
                ActionButton {id:powerConfirm;Layout.fillWidth:true;text:"Confirm";primary:true;KeyNavigation.tab:powerCancel;KeyNavigation.backtab:powerCancel;onClicked:{const action=win.pendingPower;win.pendingPower="";win.controller.power(action)}}
            }
        }
    }
    Shortcut {
        sequence:"Escape"
        onActivated:if(win.pendingPower)win.pendingPower="";else if(win.canCancel){credential.clear();win.controller.cancel()}
    }
    Connections {
        target:win.controller
        function onChanged() {
            if(!win.selectable)win.pendingPower=""
            if(win.prompt){
                credential.clear()
                if(win.keyboardPreferred)win.keyboardOpen=true
                Qt.callLater(()=>credential.forceActiveFocus())
            }else{
                credential.clear()
                if(!win.waiting)win.keyboardOpen=win.keyboardPreferred
            }
        }
    }
}
