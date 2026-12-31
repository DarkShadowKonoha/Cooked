import QtQuick
import QtQuick.Controls
import QtQuick.Controls.Basic
import QtQuick.Layouts
import QtQuick.Dialogs

ApplicationWindow {
    id: app
    visible: true
    width: 1160
    height: 820
    minimumWidth: 760
    minimumHeight: 620
    title: "Cooked"
    color: "#faf8f1"
    font.family: "Segoe UI"
    font.pixelSize: 15
    readonly property color ink: "#203f33"
    readonly property color rust: "#ac4324"
    readonly property color muted: "#64685e"
    readonly property color line: "#deddd2"
    property string page: "library"
    property string returnPage: "library"
    property int weekOffset: 0
    property var weekDays: []
    property var cart: ({items:[],sources:[]})
    property var selectedDay: ({})
    readonly property var meals: weekDays.reduce((all, day) => all.concat(day.meals), [])
    readonly property int remaining: cart.items.filter(item => !item.done).length
    readonly property bool navigating: ["library","plan","shopping"].includes(page)
    readonly property var scaled: library && dish.ingredients ? library.portions(dish.ingredients, servings.value, dish.servings || 1) : []
    property var ready: []
    property var rows: []
    property var dish: ({})
    property string cover: ""
    property string preview: ""
    property string status: ""
    property string warning: ""
    property bool busy: false
    property string checkedSource: ""
    readonly property int pad: width > 980 ? 56 : 28
    readonly property var filtered: rows.filter(r =>
        (!favorites.checked || r.favorite) &&
        [r.title,r.ingredients,r.notes,r.creator].join(" ").toLowerCase().includes(search.text.toLowerCase().trim()))

    component Heading: Text {
        textFormat: Text.PlainText
        font.family: "Georgia"
        font.pixelSize: 30
        color: ink
        wrapMode: Text.Wrap
    }
    component Hint: Text {
        textFormat: Text.PlainText
        color: muted
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }
    component Action: Button {
        id: control
        property bool primary: false
        property bool accent: false
        hoverEnabled: true
        implicitHeight: 42
        leftPadding: 18
        rightPadding: 18
        font.bold: true
        font.pixelSize: 14
        background: Rectangle {
            radius: 10
            color: control.primary ? (control.hovered ? "#89341b" : rust)
                 : control.checked ? ink : control.hovered ? "#ecebdd" : "#ffffff"
            border.color: control.activeFocus ? rust : control.primary ? rust : line
            border.width: control.activeFocus ? 2 : 1
        }
        contentItem: Text {
            text: control.text
            font: control.font
            color: control.checked || control.primary ? "white" : control.accent ? rust : ink
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
        }
        opacity: enabled ? 1 : 0.55
    }
    component ListCheck: CheckBox {
        id: mark
        indicator: Rectangle {
            x: mark.leftPadding
            y: Math.round((mark.height-height)/2)
            implicitWidth: 23; implicitHeight: 23
            radius: 6
            color: mark.checked ? ink : "white"
            border.color: mark.activeFocus ? rust : mark.checked ? ink : "#a7b0a2"
            Rectangle {
                visible: mark.checked
                x: 6; y: 5; width: 8; height: 11; rotation: 45; color: "transparent"
                Rectangle { anchors.right: parent.right; width: 2; height: 11; color: "white" }
                Rectangle { anchors.bottom: parent.bottom; width: 8; height: 2; color: "white" }
            }
        }
    }
    component Field: TextField {
        id: entry
        Layout.fillWidth: true
        implicitHeight: 44
        padding: 11
        color: ink
        selectByMouse: true
        background: Rectangle { radius: 9; color: "white"; border.color: entry.activeFocus ? ink : line }
    }
    component Area: TextArea {
        id: area
        Layout.fillWidth: true
        Layout.minimumHeight: 104
        padding: 13
        wrapMode: TextEdit.Wrap
        selectByMouse: true
        color: ink
        textFormat: TextEdit.PlainText
        background: Rectangle { radius: 10; color: "white"; border.color: area.activeFocus ? ink : line }
    }
    component Picture: Rectangle {
        id: pic
        property string path: ""
        color: "#e8e6d7"
        radius: 10
        clip: true
        Text { anchors.centerIn: parent; text: "Cooked"; font.family: "Georgia"; visible: !pic.path && parent.width>120; color: muted; font.pixelSize: 22 }
        Image {
            anchors.fill: parent
            source: pic.path
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            sourceSize.width: Math.ceil(width*1.6)
        }
    }
    function lines(text) {
        return (text || "").split("\n").filter(s => s.trim().length > 0)
    }
    function refreshKitchen() {
        weekDays = library.week(weekOffset)
        cart = library.shopping()
    }
    function browse(destination = "library") {
        page = destination
        library.cleanup()
        dish = {}
    }
    function openDish(row) {
        if (navigating) returnPage = page
        ready = []
        dish = row
        page = "recipe"
        recipeScroll.contentItem.contentY = 0
    }
    function review(row) {
        improveSheet.undoParts = ""
        dish = row
        nameField.text = row.title || ""
        source.text = row.source || ""
        author.text = row.creator || ""
        portion.value = row.servings || 0
        timing.text = row.time || ""
        loadParts(row)
        notes.text = row.notes || ""
        original.text = row.evidence || ""
        cover = row.cover || ""
        warning = row.warning || ""
        page = "review"
        editScroll.contentItem.contentY = 0
    }
    function importLink(local) {
        let url = link.text.trim() ? library.normalize(link.text) : ""
        if (link.text.trim() && !url) return
        let saved = rows.find(r => url && r.source === url)
        if (saved) {
            importer.close()
            openDish(saved)
            notify("Already in your library")
            return
        }
        importer.close()
        checkedSource = url
        busy = true
        status = "Opening video…"
        library.start(url, deep.checked, local)
    }
    function notify(msg) {
        message.text = msg
        toast.open()
        timer.restart()
    }
    function loadParts(row) {
        let groups = row.components && row.components.length ? row.components : [row]
        mainPart.text = groups[0].name || ""
        ingredients.text = groups[0].ingredients || ""
        method.text = groups[0].steps || ""
        otherParts.model = groups.length - 1
        for (let i=1; i<groups.length; ++i)
            otherParts.itemAt(i-1).populate(groups[i])
    }
    function readParts() {
        let groups = [{name:mainPart.text.trim(), ingredients:ingredients.text, steps:method.text}]
        for (let i=0; i<otherParts.count; ++i)
            groups.push(otherParts.itemAt(i).contents())
        return groups
    }
    function appendPart() {
        loadParts({components:readParts().concat([{}])})
        let next = otherParts.itemAt(otherParts.count-1)
        next.beginEdit()
    }
    function dropPart(i) {
        let groups = readParts()
        groups.splice(i,1)
        loadParts({components:groups})
    }
    function groupedRows(key) {
        let result = []
        for (let part of (dish.components || [dish])) {
            let entries = lines(part[key])
            for (let i=0; i<entries.length; ++i) {
                result.push({name:part.name || "", first:i===0})
            }
        }
        return result
    }
    readonly property var ingredientRows: groupedRows("ingredients")
    readonly property var instructionRows: groupedRows("steps")
    function sectionLabel(rows,index) {
        let row = rows[index]
        return row && row.first ? row.name : ""
    }
    Component.onCompleted: { rows = library.recipes(); refreshKitchen() }
    Connections {
        target: library
        function onKitchenChanged() { refreshKitchen() }
        function onChanged() { rows = library.recipes(); weekDays = library.week(weekOffset) }
        function onSuggestionsReady(reply) { improveSheet.handleReply(reply) }
        function onProgress(msg) { status = msg }
        function onProblem(msg) { busy = false; notify(msg) }
        function onReviewed(row) {
            busy = false
            row.source = row.source || checkedSource
            let saved = rows.find(r => row.source && r.source === row.source)
            if (saved) {
                library.cleanup()
                openDish(saved)
                notify("Already in your library")
                return
            }
            review(row)
        }
    }
    header: Rectangle {
        height: 76
        color: ink
        RowLayout {
            anchors.fill: parent
        anchors.leftMargin: pad
            anchors.rightMargin: pad
            spacing: 15
            Text {
                text: "Cooked"
                font.family: "Georgia"
                font.bold: true
                font.pixelSize: 32
                color: "#fff7df"
            }
            Text { text: "●"; color: "#f29b64"; font.pixelSize: 13; Layout.alignment: Qt.AlignBottom; Layout.bottomMargin: 21 }
            RowLayout {
                visible: navigating && !busy
                spacing: 3
                Repeater {
                    model: ["library", "plan", "shopping"]
                    Button {
                        required property string modelData
                        required property int index
                        property bool selected: page === modelData
                        Layout.preferredWidth: [90,108,145][index] - (app.width < 920 ? 13 : 0)
                        Layout.preferredHeight: 40
                        contentItem: Text {
                            id: label
                            text: ["Recipes", "Meal plan", "Groceries" + (remaining ? "  " + remaining : "")][index]
                            color: parent.selected ? ink : "#fff8e9"
                            font.bold: true; font.pixelSize: 14
                            horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        }
                        background: Rectangle { radius: 20; color: parent.selected ? "#f4edda" : parent.hovered ? "#38584b" : "transparent" }
                        onClicked: { browse(modelData); refreshKitchen() }
                    }
                }
            }
            Item { Layout.fillWidth: true }
            Hint { visible: busy; text: status; color: "white"; Layout.maximumWidth: 320 }
            Action {
                visible: busy
                text: "Cancel"
                onClicked: { busy = false; library.cancel() }
            }
            Action {
                visible: !navigating
                text: page === "review" ? "Discard changes" : returnPage === "plan" ? "‹   Meal plan" : "‹   My recipes"
                onClicked: page === "review" ? discard.open() : browse(returnPage)
            }
            Action { visible: page === "library" && !busy && app.width >= 900; text: "Write recipe"; onClicked: review({}) }
            Action {
                visible: page === "library" && !busy
                primary: true
                text: "+   Import video"
                onClicked: { link.clear(); deep.checked = false; importer.open() }
            }
            Action {
                id: saveAction
                visible: page === "review"
                primary: true
                text: "Save recipe"
                onClicked: {
                    if (!nameField.text.trim()) { notify("Give your dish a name first."); nameField.forceActiveFocus(); return }
                    let saved = library.save({
                        id: dish.id || "", favorite: dish.favorite || 0, title: nameField.text.trim(),
                        creator: author.text, source: source.text.trim(), servings: portion.value,
                        time: timing.text.trim(), components: readParts(),
                        evidence: original.text, notes: notes.text, cover: cover
                    })
                    if (saved.id) openDish(saved)
                }
            }
        }
    }

    ColumnLayout {
        visible: page === "library"
        anchors.fill: parent
        anchors.margins: pad
        anchors.topMargin: 34
        spacing: 22
        RowLayout {
            Layout.fillWidth: true
            spacing: 12
            Heading { text: "My recipes"; font.pixelSize: 38; Layout.fillWidth: true }
            Action { visible: app.width < 900 && !busy; text: "Write"; onClicked: review({}) }
            Field { id: search; placeholderText: "Search dishes or ingredients"; Layout.maximumWidth: 320 }
            Action { id: favorites; text: "♥   Favorites"; checkable: true }
        }
        Rectangle {
            visible: rows.length === 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            radius: 24
            color: "#efe8d8"
            ColumnLayout {
                anchors.centerIn: parent
                width: Math.min(parent.width-64,560)
                spacing: 18
                Text { text: "✽"; font.pixelSize: 64; color: rust; Layout.alignment: Qt.AlignHCenter }
                Heading { text: "What’s cooking?"; font.pixelSize: 42; Layout.alignment: Qt.AlignHCenter }
                Hint {
                    text: "Import a YouTube video or an Instagram Reel. Review the ingredients and steps, then save the recipe here."
                    Layout.fillWidth: true
                    font.pixelSize: 17
                    horizontalAlignment: Text.AlignHCenter
                }
                Action {
                    Layout.alignment: Qt.AlignHCenter
                    primary: true
                    enabled: !busy
                    text: "Import your first recipe"
                    onClicked: { link.clear(); deep.checked = false; importer.open() }
                }
            }
        }
        Hint { visible: rows.length > 0 && filtered.length === 0; text: "No recipes match these filters." }
        GridView {
            id: cards
            visible: rows.length > 0
            Layout.fillHeight: true
            Layout.fillWidth: true
            clip: true
            cellWidth: width / Math.max(2,Math.floor(width/305))
            cellHeight: 305
            model: filtered
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                required property var modelData
                width: cards.cellWidth - 16
                height: cards.cellHeight - 18
                radius: 15
                border.color: line
                color: hit.containsMouse ? "#fffdf4" : "white"
                Column {
                    width: parent.width
                    spacing: 10
                    Picture { path: modelData.cover; width: parent.width; height: 173 }
                    Heading {
                        x: 15; width: parent.width-30; text: modelData.title
                        textFormat: Text.PlainText
                        font.pixelSize: 21; maximumLineCount: 2; elide: Text.ElideRight
                    }
                    Hint {
                        x: 15; width: parent.width-30
                        text: [modelData.time, modelData.servings ? "Serves " + modelData.servings : "",
                               !modelData.steps || !modelData.ingredients ? "Draft" : ""].filter(Boolean).join("   •   ")
                        maximumLineCount: 1; elide: Text.ElideRight
                    }
                }
                MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: openDish(modelData) }
                Action {
                    anchors.right: parent.right; anchors.top: parent.top; anchors.margins: 10
                    text: modelData.favorite ? "♥" : "♡"
                    accent: true
                    Accessible.name: "Favorite"
                    onClicked: library.preference(modelData.id, "favorite", modelData.favorite ? 0 : 1)
                }
            }
        }
    }

    ScrollView {
        id: editScroll
        anchors.fill: parent
        visible: page === "review"
        contentWidth: availableWidth
        clip: true
        RowLayout {
            width: editScroll.availableWidth
            spacing: 25
            ColumnLayout {
                Layout.leftMargin: pad
                Layout.topMargin: 25
                Layout.bottomMargin: 50
                Layout.fillWidth: true
                Layout.preferredWidth: 560
                spacing: 12
                Heading { text: "Review recipe" }
                Hint { Layout.fillWidth: true; visible: !!warning; color: rust; text: warning }
                Field { id: nameField; placeholderText: "Dish name" }
                Field { id: source; placeholderText: "Original video link (optional)" }
                Field { id: author; placeholderText: "Creator" }
                RowLayout {
                    Hint { text: "Servings" }
                    SpinBox { id: portion; from: 0; to: 9999; editable: true }
                    Field { id: timing; placeholderText: "Time, e.g. 25 min" }
                }
                Hint { text: "Use 0 for an unknown yield. You can scale by batch." }
                Heading { text: "Recipe parts"; font.pixelSize: 24 }
                Hint { Layout.fillWidth: true; text: "For a filling, sauce or topping, add a part with its own ingredients and steps." }
                Field { id: mainPart; placeholderText: "Part name (optional), e.g. Dough" }
                Hint { text: "Ingredients"; color: ink; font.bold: true }
                Area { id: ingredients; placeholderText: "One ingredient per line, including the quantity" }
                Hint { text: "Method"; color: ink; font.bold: true }
                Area { id: method; placeholderText: "One step per line" }
                Repeater {
                    id: otherParts
                    model: 0
                    ColumnLayout {
                        required property int index
                        Layout.fillWidth: true
                        spacing: 10
                        function populate(part) {
                            partTitle.text = part.name || ""
                            partItems.text = part.ingredients || ""
                            partSteps.text = part.steps || ""
                        }
                        function contents() {
                            return {name:partTitle.text.trim(), ingredients:partItems.text, steps:partSteps.text}
                        }
                        function beginEdit() {
                            partTitle.forceActiveFocus()
                            jumpToPart.restart()
                        }
                        Timer {
                            id: jumpToPart
                            interval: 60
                            onTriggered: {
                                let flick = editScroll.contentItem
                                let y = partTitle.mapToItem(flick,0,0).y + flick.contentY
                                flick.contentY = Math.max(0, Math.min(y-48, flick.contentHeight-editScroll.availableHeight))
                            }
                        }
                        Rectangle { Layout.fillWidth: true; Layout.topMargin: 12; height: 1; color: line }
                        RowLayout {
                            Field { id: partTitle; placeholderText: "Part name, e.g. Filling" }
                            Action {
                                text: "Remove"; accent: true
                                onClicked: {
                                    if (!partTitle.text && !partItems.text && !partSteps.text) dropPart(index+1)
                                    else { removePart.partIndex = index+1; removePart.open() }
                                }
                            }
                        }
                        Hint { text: "Ingredients"; color: ink; font.bold: true }
                        Area { id: partItems; placeholderText: "One ingredient per line" }
                        Hint { text: "Method"; color: ink; font.bold: true }
                        Area { id: partSteps; placeholderText: "One step per line" }
                    }
                }
                Action { text: "+  Add part"; onClicked: appendPart() }
                Heading { text: "Notes"; font.pixelSize: 24 }
                Area { id: notes; placeholderText: "Equipment, substitutions or reminders" }
                Action { visible: !!dish.id; text: "Delete recipe"; accent: true; onClicked: confirmDelete.open() }
            }
            ColumnLayout {
                Layout.topMargin: 25
                Layout.rightMargin: pad
                Layout.preferredWidth: 370
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignTop
                spacing: 13
                RowLayout {
                    Layout.fillWidth: true
                    Action {
                        id: improveButton
                        text: "Improve draft"
                        onClicked: improveSheet.present()
                    }
                    Hint { text: "Gemini  ·  optional"; visible: !improveSheet.undoParts; Layout.fillWidth: true }
                    Action {
                        text: "Undo review"; visible: !!improveSheet.undoParts
                        onClicked: {
                            loadParts({components:JSON.parse(improveSheet.undoParts)})
                            improveSheet.undoParts = ""
                        }
                    }
                }
                Heading { text: "Source text"; font.pixelSize: 25 }
                Hint { Layout.fillWidth: true; text: "Check quantities against the original. Paste a caption here to fill the recipe." }
                Action {
                    text: "Extract from text"
                    onClicked: {
                        let result = library.parseText(original.text)
                        if (!result.ingredients && !result.steps) { notify("Add Ingredients and Instructions headings to the text."); return }
                        if (result.components) loadParts(result)
                        else if (otherParts.count) {
                            notify("No section headings detected. Add headings before replacing your recipe parts.")
                            return
                        } else {
                            if (result.ingredients) ingredients.text = result.ingredients
                            if (result.steps) method.text = result.steps
                        }
                        if (result.servings) portion.value = result.servings
                        warning = ""
                    }
                }
                Area {
                    id: original
                    Layout.minimumHeight: 380
                    placeholderText: "Ingredients\n2 eggs\n1 cup milk\n\nInstructions\nWhisk together."
                }
            }
        }
    }

    ScrollView {
        id: recipeScroll
        anchors.fill: parent
        visible: page === "recipe"
        contentWidth: availableWidth
        clip: true
        ColumnLayout {
            width: recipeScroll.availableWidth
            Item { Layout.preferredHeight: 20 }
            RowLayout {
                Layout.leftMargin: pad; Layout.rightMargin: pad
                spacing: 24
                Picture {
                    visible: !!dish.cover; path: dish.cover || ""; Layout.preferredWidth: app.width*.33; Layout.preferredHeight: 226
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { preview = dish.cover; viewer.open() } }
                }
                ColumnLayout {
                    spacing: 14
                    Heading { text: dish.title || ""; textFormat: Text.PlainText; font.pixelSize: 35; Layout.fillWidth: true }
                    Flow {
                        Layout.fillWidth: true
                        spacing: 8
                        Action { text: "Start cooking"; primary: true; enabled: !!dish.steps; onClicked: beginCooking() }
                        Action { text: "Plan meal"; onClicked: { refreshKitchen(); planDish.open() } }
                        Action { text: "+ Groceries"; enabled: !!scaled.length; onClicked: addDish() }
                    }
                    Hint { visible: !!text; text: [dish.creator,dish.time].filter(Boolean).join("   •   "); textFormat: Text.PlainText; Layout.fillWidth: true }
                    RowLayout {
                        Action { text: "Edit"; onClicked: review(dish) }
                        Action {
                            text: dish.favorite ? "♥  Saved" : "♡  Favorite"; accent: true
                            onClicked: {
                                dish = Object.assign({}, dish, {favorite:dish.favorite ? 0 : 1})
                                library.preference(dish.id,"favorite",dish.favorite)
                            }
                        }
                        Action { text: "Source  ↗"; visible: !!dish.source; onClicked: Qt.openUrlExternally(dish.source) }
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; Layout.margins: 22; height: 1; color: line }
            RowLayout {
                Layout.leftMargin: pad; Layout.rightMargin: pad
                Hint { text: dish.servings ? "Serves" : "Batch ×" }
                SpinBox {
                    id: servings
                    from: 1; to: 9999; editable: true
                    value: dish.target || 1
                    onValueModified: library.preference(dish.id,"target",value)
                }
                Action {
                    text: "Reset"
                    onClicked: { servings.value = dish.servings || 1; library.preference(dish.id,"target",servings.value) }
                }
                Item { Layout.fillWidth: true }
                Hint { text: ready.length + " of " + scaled.length + " ready"; visible: scaled.length>0 }
            }
            Repeater {
                model: dish.components || [dish]
                ColumnLayout {
                    id: sectionCard
                    required property var modelData
                    required property int index
                    readonly property int itemStart: (dish.components || []).slice(0,index).reduce((acc,g)=>acc+lines(g.ingredients).length,0)
                    Layout.fillWidth: true
                    Layout.leftMargin: pad; Layout.rightMargin: pad
                    Layout.topMargin: 18; Layout.bottomMargin: 14
                    spacing: 16
                    Rectangle {
                        Layout.fillWidth: true; implicitHeight: sectionTitle.implicitHeight+22
                        visible: !!sectionCard.modelData.name
                        radius: 12; color: "#eeeada"
                        Heading {
                            id: sectionTitle
                            x: 16; width: parent.width-32; anchors.verticalCenter: parent.verticalCenter
                            text: sectionCard.modelData.name || ""; font.pixelSize: 26
                        }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 35
                        ColumnLayout {
                            Layout.preferredWidth: 350; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                            visible: !!sectionCard.modelData.ingredients
                            spacing: 12
                            Heading { text: "Ingredients"; font.pixelSize: 25 }
                            Repeater {
                                model: lines(sectionCard.modelData.ingredients).length
                                ListCheck {
                                    id: ingredient
                                    required property int index
                                    readonly property int flatIndex: sectionCard.itemStart + index
                                    checked: ready.includes(flatIndex)
                                    onToggled: toggleReady(flatIndex)
                                    Layout.fillWidth: true
                                    contentItem: Text {
                                        leftPadding: ingredient.indicator.width + 9
                                        text: scaled[ingredient.flatIndex] || ""; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                        color: ingredient.checked ? muted : ink; font.pixelSize: 16
                                        font.strikeout: ingredient.checked
                                    }
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.preferredWidth: 510; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
                            visible: !!sectionCard.modelData.steps
                            spacing: 16
                            Heading { text: "Method"; font.pixelSize: 25 }
                            Repeater {
                                model: lines(sectionCard.modelData.steps)
                                RowLayout {
                                    required property string modelData
                                    required property int index
                                    spacing: 14
                                    Layout.fillWidth: true
                                    Rectangle {
                                        width: 30; height: 30; radius: 15; color: "#e9ebdb"
                                        Layout.alignment: Qt.AlignTop
                                        Text { anchors.centerIn: parent; color: ink; font.bold: true; text: index+1 }
                                    }
                                    Text {
                                        Layout.fillWidth: true
                                        text: modelData; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                        color: ink; lineHeight: 1.25; font.pixelSize: 17
                                    }
                                }
                            }
                        }
                    }
                }
            }
            Heading { Layout.leftMargin: pad; visible: !!dish.notes; text: "Notes"; font.pixelSize: 24 }
            Hint { Layout.leftMargin: pad; Layout.rightMargin: pad; text: dish.notes || ""; textFormat: Text.PlainText; Layout.fillWidth: true }
            Item { Layout.preferredHeight: 35 }
        }
    }

    Popup {
        id: viewer
        anchors.centerIn: parent
        width: app.width - 100
            height: app.height - 100
        modal: true
        background: Rectangle { color: "#18291f"; radius: 12 }
        contentItem: Image {
            source: preview
            fillMode: Image.PreserveAspectFit
            MouseArea { anchors.fill: parent; onClicked: viewer.close() }
        }
    }
    component Sheet: Dialog {
        anchors.centerIn: Overlay.overlay
        modal: true
        width: Math.min(app.width - 50, 565)
        padding: 25
        background: Rectangle { color: "#faf8f1"; radius: 18 }
    }
    function addDish() {
        library.shopFor([{recipe:dish.id, count:servings.value}])
        browse("shopping")
    }
    function toggleReady(i) {
        ready = ready.includes(i) ? ready.filter(n=>n !== i) : ready.concat([i])
    }
    function showWeek(offset) {
        weekOffset = offset
        weekDays = library.week(offset)
    }
    function pickDay(day) {
        selectedDay = day
        mealSearch.clear()
        picker.open()
    }
    function schedule(row,day,count) {
        library.planMeal(day.date,row.id,count)
        picker.close()
        planDish.close()
    }
    function openMeal(meal) {
        let recipe = rows.find(row=>row.id === meal.recipe)
        if (recipe) openDish(Object.assign({},recipe,{target:meal.count}))
    }
    function shopWeek() {
        library.shopFor(meals)
        if (meals.some(m=>cart.sources.some(s=>s.id === m.id))) browse("shopping")
        else notify("Add ingredients to the planned recipes first.")
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: pad
        anchors.topMargin: 28
        anchors.bottomMargin: 18
        visible: page === "plan"
        spacing: 14
        RowLayout {
            Heading { text: "Meal plan"; font.pixelSize: 36; Layout.fillWidth: true }
            Action { text: "Shop this week"; primary: true; enabled: meals.length > 0; onClicked: shopWeek() }
        }
        RowLayout {
            spacing: 9
            Action { text: "‹"; Accessible.name: "Previous week"; onClicked: showWeek(weekOffset-1) }
            Action { text: "This week"; onClicked: showWeek(0) }
            Action { text: "›"; Accessible.name: "Next week"; onClicked: showWeek(weekOffset+1) }
            Hint {
                Layout.leftMargin: 8
                text: weekDays.length ? weekDays[0].label + "  –  " + weekDays[6].label + "  " + weekDays[6].date.slice(0,4) : ""
            }
            Item { Layout.fillWidth: true }
            Hint { text: meals.length === 1 ? "1 meal" : meals.length + " meals" }
        }
        ListView {
            id: planner
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            spacing: 8
            model: weekDays
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                required property var modelData
                id: dayCard
                width: planner.width - 15
                height: Math.max(74, bookings.implicitHeight + 20)
                radius: 14
                color: modelData.today ? "#eef1e3" : "white"
                border.color: modelData.today ? "#93a88c" : line
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 12
                    spacing: 16
                    Column {
                        Layout.leftMargin: 7
                        Layout.preferredWidth: 120
                        Heading { text: dayCard.modelData.name; font.pixelSize: 20 }
                        Hint { text: dayCard.modelData.label + (dayCard.modelData.today ? "   •   Today" : ""); color: dayCard.modelData.today ? rust : muted }
                    }
                    ColumnLayout {
                        id: bookings
                        Layout.fillWidth: true
                        spacing: 7
                        Repeater {
                            model: dayCard.modelData.meals
                            RowLayout {
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 12
                                Picture { visible: !!modelData.cover; path: modelData.cover; Layout.preferredWidth: 60; Layout.preferredHeight: 50 }
                                Text {
                                    Layout.fillWidth: true
                                    text: modelData.title
                                    textFormat: Text.PlainText
                                    color: ink; font.bold: true; font.pixelSize: 16
                                    maximumLineCount: 2; wrapMode: Text.Wrap; elide: Text.ElideRight
                                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: openMeal(modelData) }
                                }
                                Hint { text: modelData.serves ? "Serves " + modelData.count : modelData.count + "× batch" }
                                Action { text: "×"; Accessible.name: "Remove meal"; onClicked: library.unplan(modelData.id) }
                            }
                        }
                    }
                    Action {
                        text: "+  Add meal"
                        onClicked: {
                            if (!rows.length) { browse(); notify("Save a recipe to plan your first meal."); return }
                            pickDay(dayCard.modelData)
                        }
                    }
                }
            }
        }
    }
    Sheet {
        id: planDish
        ColumnLayout {
            width: parent.width; spacing: 14
            Heading { text: "Plan a meal" }
            Hint { Layout.fillWidth: true; text: (dish.title || "") + (dish.servings ? "   •   Serves " : "   •   Batch × ") + servings.value }
            RowLayout {
                Action { text: "‹  Previous"; onClicked: showWeek(weekOffset-1) }
                Action { text: "This week"; onClicked: showWeek(0) }
                Action { text: "Next  ›"; onClicked: showWeek(weekOffset+1) }
            }
            Repeater {
                model: weekDays
                Action {
                    required property var modelData
                    Layout.fillWidth: true
                    text: modelData.name + "   " + modelData.label + (modelData.today ? "   •   Today" : "")
                    onClicked: {
                        schedule(dish,modelData,servings.value)
                        browse("plan")
                    }
                }
            }
        }
    }
    Sheet {
        id: picker
        onOpened: mealSearch.forceActiveFocus()
        ColumnLayout {
            width: parent.width; spacing: 14
            Heading { text: "Add to " + (selectedDay.name || "") }
            Field { id: mealSearch; placeholderText: "Search your recipes" }
            ListView {
                id: choices
                clip: true
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(app.height-250,350)
                model: rows.filter(r=>r.title.toLowerCase().includes(mealSearch.text.trim().toLowerCase()))
                ScrollBar.vertical: ScrollBar {}
                Hint { visible: choices.count === 0; text: "No matching recipes." }
                delegate: RowLayout {
                    required property var modelData
                    width: choices.width-16
                    height: 70
                    Picture { visible: !!modelData.cover; path: modelData.cover; Layout.preferredWidth: 56; Layout.preferredHeight: 54 }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Hint { Layout.fillWidth: true; text: modelData.title; color: ink; font.bold: true; maximumLineCount: 2; elide: Text.ElideRight }
                        Hint { text: modelData.servings ? "Servings" : "Batches" }
                    }
                    SpinBox { id: planned; from: 1; to: 9999; value: modelData.target || 1; editable: true }
                    Action { text: "Add"; primary: true; onClicked: schedule(modelData,selectedDay,planned.value) }
                }
            }
        }
    }
    function copyGroceries() {
        library.copyText(cart.items.filter(row=>!row.done).map(row=>row.text).join("\n"))
        notify("Copied the remaining ingredients")
    }
    function addExtra() {
        library.extra(extraItem.text)
        extraItem.clear()
        extraItem.forceActiveFocus()
    }
    RowLayout {
        anchors.fill: parent
        anchors.margins: pad
        anchors.topMargin: 32
        anchors.bottomMargin: 28
        visible: page === "shopping"
        spacing: 22
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 15
            RowLayout {
                Heading { text: "Groceries"; font.pixelSize: 36; Layout.fillWidth: true }
                Action { text: "Copy remaining"; enabled: remaining > 0; onClicked: copyGroceries() }
            }
            RowLayout {
                Field { id: extraItem; placeholderText: "Add another item"; onAccepted: addExtra() }
                Action { text: "+ Add"; primary: true; enabled: !!extraItem.text.trim(); onClicked: addExtra() }
            }
            RowLayout {
                Hint { text: cart.items.length ? remaining + " left  ·  " + (cart.items.length-remaining) + " picked up" : "Your list is empty" }
                Rectangle {
                    Layout.fillWidth: true; height: 6; radius: 3; color: "#ebe7da"
                    Rectangle {
                        height: 6; radius: 3; color: "#638758"
                        width: cart.items.length ? parent.width*(1 - remaining/cart.items.length) : 0
                    }
                }
            }
            ListView {
                id: shoppingRows
                Layout.fillHeight: true
                Layout.fillWidth: true
                clip: true
                model: cart.items
                spacing: 6
                ScrollBar.vertical: ScrollBar {}
                delegate: Rectangle {
                    required property var modelData
                    width: shoppingRows.width-12
                    height: Math.max(66, entryRow.implicitHeight+20)
                    radius: 10
                    border.color: line
                    color: modelData.done ? "#efefe5" : "white"
                    RowLayout {
                        id: entryRow
                        anchors.verticalCenter: parent.verticalCenter
                        x: 12
                        width: parent.width-24
                        ListCheck {
                            id: tickBox
                            Layout.fillWidth: true
                            checked: modelData.done
                            Accessible.name: modelData.text
                            onToggled: library.tick(modelData.text,checked)
                            contentItem: Column {
                                leftPadding: tickBox.indicator.width + 12
                                spacing: 3
                                Hint {
                                    width: parent.width-parent.leftPadding
                                    text: modelData.text
                                    font.pixelSize: 17; font.strikeout: modelData.done
                                    color: modelData.done ? muted : ink
                                }
                                Hint { width: parent.width-parent.leftPadding; text: modelData.sources.join("   •   "); font.pixelSize: 12 }
                            }
                        }
                        Action {
                            visible: modelData.extraIds.length > 0
                            text: "×"; Accessible.name: "Remove extra"
                            onClicked: modelData.extraIds.forEach(uid=>library.dropSource(uid))
                        }
                    }
                }
            }
        }
        Rectangle {
            Layout.preferredWidth: Math.min(325,app.width*0.31)
            Layout.fillHeight: true
            color: "#ede8d9"; radius: 18
            ColumnLayout {
                anchors.fill: parent; anchors.margins: 18
                spacing: 14
                Heading { text: "On the list"; font.pixelSize: 24 }
                Hint {
                    Layout.fillWidth: true
                    text: "Add ingredients from a recipe or shop your meal plan. Re-add a recipe to update its portions."
                }
                Action { text: "Open meal plan"; onClicked: { refreshKitchen(); browse("plan") } }
                ListView {
                    id: shoppingSources
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    model: cart.sources.filter(s=>s.title !== "Extra")
                    spacing: 10
                    ScrollBar.vertical: ScrollBar {}
                    delegate: RowLayout {
                        required property var modelData
                        width: shoppingSources.width-8
                        Hint { text: modelData.title; Layout.fillWidth: true; color: ink; font.bold: true }
                        Action { text: "×"; Accessible.name: "Remove recipe ingredients"; onClicked: library.dropSource(modelData.id) }
                    }
                }
                Action { text: "Clear list"; accent: true; visible: cart.items.length > 0; onClicked: clearShopping.open() }
            }
        }
    }
    Sheet {
        id: clearShopping
        title: "Clear all groceries and check marks?"
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: library.dropSource("")
    }
    readonly property var directions: lines(dish.steps)
    property int stepIndex: 0
    property int secondsLeft: 0
    property double deadline: 0
    property int clockStep: 0
    property bool rang: false
    function durationIn(text) {
        let match = text.match(/\b(\d+(?:\.\d+)?)\s*(?:(?:[-–—]|to)\s*\d+\s*)?(hours?|hrs?|minutes?|mins?|seconds?|secs?)\b/i)
        if (!match) return 0
        if (/[\/\d.]\s*$/.test(text.slice(0,match.index))) return 0
        let unit = match[2].toLowerCase()[0]
        return Math.min(86399, Math.round(Number(match[1]) * (unit === "h" ? 3600 : unit === "m" ? 60 : 1)))
    }
    function timeText(t) {
        return Math.floor(t/60) + ":" + String(t%60).padStart(2,"0")
    }
    function moveStep(n) {
        stepIndex = n
        directionText.contentItem.contentY = 0
        if (!secondsLeft && !rang) minuteBox.value = Math.ceil(durationIn(directions[n] || "")/60) || 5
    }
    function beginCooking() {
        moveStep(0)
        cooking.open()
    }
    function startClock(seconds) {
        if (seconds <= 0) return
        if (!secondsLeft) clockStep = stepIndex+1
        rang = false
        secondsLeft = seconds
        deadline = Date.now() + seconds*1000
    }
    function resetClock() {
        deadline = 0
        secondsLeft = 0
        rang = false
    }
    Timer {
        interval: 250; repeat: true
        running: deadline > 0
        onTriggered: {
            secondsLeft = Math.max(0, Math.ceil((deadline-Date.now())/1000))
            if (secondsLeft === 0) {
                deadline = 0
                rang = true
                library.ring()
            }
        }
    }
    Popup {
        id: cooking
        anchors.centerIn: Overlay.overlay
        width: app.width-40; height: app.height-40
        modal: true
        closePolicy: Popup.NoAutoClose
        padding: 24
        background: Rectangle { radius: 18; color: "#faf8f1" }
        function leave() { resetClock(); close() }
        Shortcut { sequence: "Right"; enabled: cooking.opened && stepIndex+1 < directions.length; onActivated: moveStep(stepIndex+1) }
        Shortcut { sequence: "Left"; enabled: cooking.opened && stepIndex > 0; onActivated: moveStep(stepIndex-1) }
        Shortcut { sequence: "Escape"; enabled: cooking.opened; onActivated: cooking.leave() }
        contentItem: ColumnLayout {
            spacing: 16
            RowLayout {
                Heading { text: dish.title || ""; font.pixelSize: 26; Layout.fillWidth: true; maximumLineCount: 1; elide: Text.ElideRight }
                Hint { text: dish.servings ? "Serves " + servings.value : servings.value + "× batch" }
                Action { text: "Exit cooking"; onClicked: cooking.leave() }
            }
            RowLayout {
                Layout.fillHeight: true
                Layout.fillWidth: true
                spacing: 18
                Rectangle {
                    radius: 14; color: "#eeeada"
                    Layout.preferredWidth: Math.min(330,app.width*.30)
                    Layout.fillHeight: true
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: 16
                        Heading { text: "Ingredients"; font.pixelSize: 23 }
                        Hint { text: ready.length + " of " + scaled.length + " ready" }
                        ListView {
                            id: mise
                            Layout.fillWidth: true; Layout.fillHeight: true
                            clip: true; spacing: 7
                            model: scaled
                            ScrollBar.vertical: ScrollBar {}
                            delegate: Column {
                                required property int index
                                required property string modelData
                                width: mise.width-9
                                Hint {
                                    width: parent.width; color: rust; font.bold: true
                                    visible: !!text
                                    text: sectionLabel(ingredientRows,index)
                                }
                                ListCheck {
                                id: part
                                width: parent.width
                                checked: ready.includes(index)
                                onToggled: toggleReady(index)
                                contentItem: Hint {
                                    text: modelData; font.pixelSize: 16
                                    leftPadding: part.indicator.width + 9
                                    color: part.checked ? muted : ink
                                    font.strikeout: part.checked
                                }
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    Layout.fillWidth: true; Layout.fillHeight: true
                    radius: 15; color: "white"; border.color: line
                    ColumnLayout {
                        anchors.fill: parent; anchors.margins: app.width > 900 ? 30 : 15
                        spacing: 18
                        Heading {
                            Layout.fillWidth: true
                            text: instructionRows[stepIndex] ? instructionRows[stepIndex].name : ""
                            font.pixelSize: 22; visible: !!text
                        }
                        Hint { text: "STEP   " + (stepIndex+1) + "   OF   " + directions.length; color: rust; font.bold: true; font.letterSpacing: 1.5 }
                        Row {
                            id: stepTrack
                            Layout.fillWidth: true
                            spacing: Math.min(5,width/(2*Math.max(1,directions.length)))
                            Repeater {
                                model: directions.length
                                Rectangle {
                                    required property int index
                                    height: 5; width: stepTrack.width / directions.length - stepTrack.spacing
                                    radius: 2; color: index <= stepIndex ? rust : line
                                }
                            }
                        }
                        ScrollView {
                            id: directionText
                            clip: true; Layout.fillHeight: true; Layout.fillWidth: true
                            contentWidth: availableWidth
                            Heading { width: directionText.availableWidth-14; text: directions[stepIndex] || ""; lineHeight: 1.25; font.pixelSize: app.width > 960 ? 31 : 24 }
                        }
                        ColumnLayout {
                            visible: !secondsLeft && !rang
                            Hint { text: "Step timer" }
                            Flow {
                                Layout.fillWidth: true
                                spacing: 7
                                Action {
                                    property int suggested: durationIn(directions[stepIndex] || "")
                                    visible: suggested > 0
                                    text: "Start  " + timeText(suggested)
                                    onClicked: startClock(suggested)
                                }
                                SpinBox { id: minuteBox; from: 1; to: 999; editable: true; Accessible.name: "Minutes" }
                                Action { text: "Start min"; onClicked: startClock(minuteBox.value * 60) }
                            }
                        }
                        RowLayout {
                            visible: !!secondsLeft || rang
                            Heading { text: rang ? "Time’s up" : timeText(secondsLeft); color: rust; font.pixelSize: 25 }
                            Hint { text: "Step " + clockStep; Layout.fillWidth: true }
                            Action { visible: !!secondsLeft; text: deadline ? "Pause" : "Resume"; onClicked: { if (deadline) deadline = 0; else startClock(secondsLeft) } }
                            Action { text: rang ? "Done" : "Cancel"; onClicked: resetClock() }
                        }
                        RowLayout {
                            Action { text: "‹  Back"; enabled: stepIndex > 0; onClicked: moveStep(stepIndex-1) }
                            Item { Layout.fillWidth: true }
                            Action {
                                primary: true
                                text: stepIndex+1 === directions.length ? "Finish" : "Next step   ›"
                                onClicked: stepIndex+1 === directions.length ? cooking.leave() : moveStep(stepIndex+1)
                            }
                        }
                    }
                }
            }
        }
    }
    Sheet {
        id: improveSheet
        width: Math.min(app.width-48, 740)
        height: Math.min(app.height-48, 700)
        closePolicy: Popup.CloseOnEscape
        property string phase: "confirm"
        property string keyStatus: ""
        property bool filteredAll: false
        property string feedback: ""
        property var parts: []
        property var proposals: []
        property var chosen: []
        property string before: ""
        property string undoParts: ""
        function present() {
            parts = readParts()
            before = JSON.stringify(parts)
            feedback = ""
            proposals = []
            chosen = []
            keyStatus = library.keyState()
            phase = keyStatus === "saved" || keyStatus === "file" ? "confirm" : "key"
            filteredAll = false
            if (keyStatus === "unavailable") feedback = "Check the .env in %LOCALAPPDATA%\\Cooked and Windows Credential Manager."
            payload.text = library.reviewText(parts,original.text)
            open()
            if (phase === "key") tokenEntry.forceActiveFocus()
        }
        function storeKey() {
            let err = library.storeKey(tokenEntry.text)
            tokenEntry.clear()
            feedback = err
            if (err) return
            keyStatus = "saved"
            phase = "confirm"
        }
        function send() {
            if (phase !== "confirm" || !["file","saved"].includes(keyStatus)) return
            feedback = library.improve(parts,payload.text)
            if (!feedback) phase = "sending"
        }
        function handleReply(reply) {
            if (!visible || phase !== "sending") return
            if (reply.error) {
                phase = "confirm"
                feedback = reply.error
                return
            }
            proposals = reply.items || []
            filteredAll = !!reply.filtered
            chosen = []
            phase = "results"
        }
        function selectChange(i) {
            chosen = chosen.includes(i) ? chosen.filter(n=>n!==i) : chosen.concat([i])
        }
        function applyChanges() {
            if (phase !== "results" || !chosen.length) return
            if (before !== JSON.stringify(readParts())) {
                feedback = "The recipe changed. Close and start a fresh review."
                return
            }
            let edits = JSON.parse(before)
            // Insert in reverse order after a fixed step so related additions keep their order.
            let selected = proposals.filter((p,i)=>chosen.includes(i))
            for (let p of selected.filter(p=>p.after).reverse().concat(selected.filter(p=>!p.after))) {
                let row = edits[p.part]
                let field = p.kind === "step" ? "steps" : "ingredients"
                let values = lines(row[field])
                if (p.original) {
                    let target = values.findIndex(s=>s.trim() === p.original)
                    if (target < 0) { feedback = "The quantity no longer matches. Review the draft again."; return }
                    values[target] = p.text
                } else if (p.after) {
                    let anchor = values.findIndex(s=>s.trim() === p.after)
                    if (anchor < 0) { feedback = "The step no longer matches. Review the draft again."; return }
                    values.splice(anchor+1,0,p.text)
                } else values.push(p.text)
                row[field] = values.join("\n")
            }
            undoParts = before
            loadParts({components:edits})
            close()
            notify("Updated the draft. Check the quantities before saving.")
        }
        onClosed: {
            tokenEntry.clear()
            if (phase === "sending") library.stopImprove()
            parts = []; proposals = []; chosen = []
            payload.clear()
            before = ""; feedback = ""; phase = "confirm"
        }
        contentItem: ColumnLayout {
            spacing: 13
            RowLayout {
                Layout.fillWidth: true
                Heading { text: improveSheet.phase === "results" ? "Review suggestions" : "Improve draft"; Layout.fillWidth: true; font.pixelSize: 29 }
                Action {
                    visible: improveSheet.phase === "confirm" && improveSheet.keyStatus === "saved"
                    text: "Manage key"
                    onClicked: { improveSheet.feedback = ""; improveSheet.phase = "key"; tokenEntry.forceActiveFocus() }
                }
            }
            Hint {
                visible: !!improveSheet.feedback
                text: improveSheet.feedback; color: rust; Layout.fillWidth: true
            }
            ColumnLayout {
                visible: improveSheet.phase === "key"
                Layout.fillWidth: true; Layout.fillHeight: true
                spacing: 16
                Hint { Layout.fillWidth: true; color: ink; font.bold: true; text: "Gemini is optional. Local extraction works without a key." }
                Hint {
                    Layout.fillWidth: true
                    text: improveSheet.keyStatus === "saved"
                        ? "A key is stored for this Windows account on this PC. Enter a new key to replace it, or remove the saved key."
                        : "Enter your Gemini API key below. Cooked stores it in Windows Credential Manager for your account on this PC."
                }
                Field {
                    id: tokenEntry
                    echoMode: TextInput.Password
                    passwordMaskDelay: 0
                    inputMethodHints: Qt.ImhHiddenText | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                    placeholderText: "Gemini API key"
                    onAccepted: if (text.trim()) improveSheet.storeKey()
                }
                Hint {
                    Layout.fillWidth: true
                    text: "Saving the key stays local. Only Send to Gemini contacts Google, using your key for authentication. Google’s usage limits and billing may apply."
                }
                Action { text: "Open Google AI Studio"; onClicked: Qt.openUrlExternally("https://aistudio.google.com/apikey") }
                Item { Layout.fillHeight: true }
                RowLayout {
                    Action {
                        visible: improveSheet.keyStatus === "saved"; accent: true; text: "Forget key"
                        onClicked: {
                            let err = library.forgetKey()
                            tokenEntry.clear()
                            if (err) { improveSheet.feedback = err; return }
                            improveSheet.keyStatus = "empty"
                            improveSheet.feedback = "Key removed from this PC."
                        }
                    }
                    Item { Layout.fillWidth: true }
                    Action {
                        text: improveSheet.keyStatus === "saved" ? "Back" : "Cancel"
                        onClicked: {
                            tokenEntry.clear()
                            if (improveSheet.keyStatus === "saved") { improveSheet.phase = "confirm"; improveSheet.feedback = "" }
                            else improveSheet.close()
                        }
                    }
                    Action { text: "Save key"; primary: true; enabled: !!tokenEntry.text.trim(); onClicked: improveSheet.storeKey() }
                }
            }
            ColumnLayout {
                visible: improveSheet.phase === "confirm"
                Layout.fillWidth: true; Layout.fillHeight: true
                spacing: 12
                Hint { Layout.fillWidth: true; text: "Google Gemini will receive the text below and a request to find missing ingredients, amounts and steps. You can remove links or private details before sending." }
                Hint {
                    Layout.fillWidth: true; font.bold: true; color: ink
                    text: improveSheet.keyStatus === "file" ? "Review what you’ll send   •   Key from local .env" : "Review what you’ll send"
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    contentWidth: availableWidth
                    TextArea {
                        id: payload
                        textFormat: TextEdit.PlainText
                        selectByMouse: true
                        wrapMode: TextEdit.Wrap
                        padding: 14; color: ink
                        background: Rectangle { radius: 10; color: "white"; border.color: line }
                    }
                }
                Hint {
                    Layout.fillWidth: true
                    text: "Text only  ·  " + payload.text.length + " / 48,000 characters. Your draft stays editable after review."
                }
                RowLayout {
                    Action { text: "Cancel"; onClicked: improveSheet.close() }
                    Item { Layout.fillWidth: true }
                    Action {
                        primary: true; text: "Send to Gemini"
                        enabled: !!payload.text.trim() && payload.text.length <= 48000
                        onClicked: improveSheet.send()
                    }
                }
            }
            ColumnLayout {
                visible: improveSheet.phase === "sending"
                Layout.fillHeight: true; Layout.fillWidth: true
                BusyIndicator { running: parent.visible; Layout.alignment: Qt.AlignHCenter }
                Hint { text: "Checking your draft with Gemini…"; Layout.alignment: Qt.AlignHCenter }
                Action { text: "Stop review"; Layout.alignment: Qt.AlignHCenter; onClicked: improveSheet.close() }
            }
            ColumnLayout {
                visible: improveSheet.phase === "results"
                Layout.fillHeight: true; Layout.fillWidth: true
                spacing: 12
                Hint {
                    Layout.fillWidth: true
                    text: improveSheet.proposals.length
                        ? "Choose the changes to apply. Compare each suggestion with its source quote, especially amounts."
                        : improveSheet.filteredAll
                        ? "Gemini proposed changes, but none passed the source and recipe checks. Compare the draft with the caption before adding anything."
                        : "Gemini found no additions in the supplied text. If a quantity or step appears only in the video, add that detail to the source text and try again."
                }
                ListView {
                    id: suggestions
                    Layout.fillWidth: true; Layout.fillHeight: true
                    spacing: 9; clip: true
                    model: improveSheet.proposals
                    ScrollBar.vertical: ScrollBar {}
                    delegate: Rectangle {
                        id: proposalCard
                        required property int index
                        required property var modelData
                        width: suggestions.width-12
                        implicitHeight: proposed.implicitHeight+25
                        radius: 12
                        border.color: proposed.checked ? ink : line
                        color: proposed.checked ? "#edf0e3" : "white"
                        ListCheck {
                            id: proposed
                            anchors.centerIn: parent
                            width: parent.width-20
                            checked: improveSheet.chosen.includes(proposalCard.index)
                            onToggled: improveSheet.selectChange(proposalCard.index)
                            contentItem: Column {
                                width: proposed.width-proposed.leftPadding-proposed.rightPadding
                                leftPadding: proposed.indicator.width+14; spacing: 6
                                Hint {
                                    width: parent.width-parent.leftPadding; color: rust; font.bold: true
                                    text: ((improveSheet.parts[modelData.part] || {}).name || "Part " + (modelData.part+1))
                                          + "   •   " + ({step:"Add step",quantity:"Update amount",ingredient:"Add ingredient"})[modelData.kind]
                                }
                                Hint { visible: !!text; text: modelData.original; font.strikeout: true; width: parent.width-parent.leftPadding }
                                Hint { text: modelData.text; width: parent.width-parent.leftPadding; font.pixelSize: 17; color: ink }
                                Hint { visible: !!modelData.after; text: "After: " + modelData.after; width: parent.width-parent.leftPadding }
                                Hint { text: "Source: “" + modelData.quote + "”"; width: parent.width-parent.leftPadding; font.italic: true }
                            }
                        }
                    }
                }
                RowLayout {
                    Action { text: "Discard"; onClicked: improveSheet.close() }
                    Item { Layout.fillWidth: true }
                    Action {
                        text: "Apply selected (" + improveSheet.chosen.length + ")"
                        primary: true; enabled: improveSheet.chosen.length > 0
                        onClicked: improveSheet.applyChanges()
                    }
                }
            }
        }
    }
    Sheet {
        id: importer
        onOpened: link.forceActiveFocus()
        ColumnLayout {
            width: parent.width
            spacing: 16
            Heading { text: "Import a recipe" }
            RowLayout {
                Field { id: link; placeholderText: "YouTube or Instagram link"; onAccepted: importLink("") }
                Action {
                    text: "Paste link"
                    onClicked: { link.selectAll(); link.paste(); link.forceActiveFocus() }
                }
            }
            CheckBox { id: deep; text: "Analyze video frames and missing speech locally" }
            Hint {
                Layout.fillWidth: true
                text: deep.checked ? "Up to 20 minutes or 250 MB. Speech recognition may download a 75 MB model once."
                                   : "Uses the public description, captions and cover photo."
            }
            RowLayout {
                Action { text: "Local video…"; onClicked: video.open() }
                Action { text: "Paste text"; onClicked: {
                    let url = link.text.trim() ? library.normalize(link.text) : ""
                    if (link.text.trim() && !url) return
                    importer.close(); review({source:url}); original.forceActiveFocus()
                } }
                Item { Layout.fillWidth: true }
                Action { primary: true; text: "Import"; enabled: !!link.text.trim(); onClicked: importLink("") }
            }
        }
    }
    FileDialog {
        id: video
        nameFilters: ["Video files (*.mp4 *.mov *.mkv *.webm *.avi)"]
        onAccepted: importLink(selectedFile.toString())
    }
    Sheet {
        id: removePart
        property int partIndex: -1
        title: "Remove this part, its ingredients and steps?"
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: dropPart(partIndex)
    }
    Sheet {
        id: discard
        title: "Discard your edits?"
        standardButtons: Dialog.Discard | Dialog.Cancel
        onDiscarded: dish.id ? openDish(dish) : browse()
    }
    Sheet {
        id: confirmDelete
        title: "Delete this recipe from your library?"
        standardButtons: Dialog.Yes | Dialog.No
        onAccepted: { library.remove(dish.id); browse() }
    }
    Popup {
        id: toast
        anchors.centerIn: parent
        width: Math.min(app.width-60,520)
        background: Rectangle { color: ink; radius: 12 }
        contentItem: Hint { id: message; color: "white"; padding: 10 }
        Timer { id: timer; interval: 5000; onTriggered: toast.close() }
    }
}
