import QtQuick
import QtQuick.Controls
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
    property var rows: []
    property var dish: ({})
    property var frames: []
    property var pictures: []
    property string cover: ""
    property string preview: ""
    property string status: ""
    property string warning: ""
    property bool busy: false
    property int picking: -1
    property string checkedSource: ""
    readonly property int pad: width > 980 ? 56 : 28
    readonly property var filtered: rows.filter(r =>
        (!favorites.checked || r.favorite) &&
        [r.title,r.ingredients,r.notes,r.creator].join(" ").toLowerCase().includes(search.text.toLowerCase().trim()))

    component Heading: Text {
        font.family: "Georgia"
        font.pixelSize: 30
        color: ink
        wrapMode: Text.Wrap
    }
    component Hint: Text {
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
        Text { anchors.centerIn: parent; text: "+"; visible: !pic.path; color: muted; font.pixelSize: 23 }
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
    function browse() {
        page = "library"
        library.cleanup()
        frames = []
        dish = {}
    }
    function openDish(row) {
        dish = row
        page = "recipe"
        recipeScroll.contentItem.contentY = 0
    }
    function review(row) {
        dish = row
        nameField.text = row.title || ""
        source.text = row.source || ""
        author.text = row.creator || ""
        portion.value = row.servings || 0
        timing.text = row.time || ""
        ingredients.text = row.ingredients || ""
        method.text = row.steps || ""
        notes.text = row.notes || ""
        original.text = row.evidence || ""
        cover = row.cover || ""
        frames = row.frames || []
        pictures = row.pictures || []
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
    function choose(index) {
        picking = index
        gallery.open()
    }
    function setPicture(uri) {
        if (picking < 0) cover = uri
        else {
            let copy = pictures.slice()
            copy[picking] = uri
            pictures = copy
        }
        gallery.close()
    }
    Component.onCompleted: rows = library.recipes()
    Connections {
        target: library
        function onChanged() { rows = library.recipes() }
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
            Item { Layout.fillWidth: true }
            Hint { visible: busy; text: status; color: "white"; Layout.maximumWidth: 320 }
            Action {
                visible: busy
                text: "Cancel"
                onClicked: { busy = false; library.cancel() }
            }
            Action {
                visible: page !== "library"
                text: page === "review" ? "Discard changes" : "‹   My recipes"
                onClicked: page === "review" ? discard.open() : browse()
            }
            Action { visible: page === "library" && !busy; text: "Write recipe"; onClicked: review({}) }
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
                    let values = lines(ingredients.text)
                    let urls = values.map((s,i) => pictures[i] || "")
                    let saved = library.save({
                        id: dish.id || "", favorite: dish.favorite || 0, title: nameField.text.trim(),
                        creator: author.text, source: source.text.trim(), servings: portion.value,
                        time: timing.text.trim(), ingredients: values.join("\n"), steps: lines(method.text).join("\n"),
                        evidence: original.text, notes: notes.text, cover: cover, pictures: urls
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
                RowLayout {
                    Picture {
                        path: cover; Layout.preferredWidth: 108; Layout.preferredHeight: 90
                        MouseArea { anchors.fill: parent; onClicked: choose(-1) }
                    }
                    ColumnLayout {
                        Field { id: nameField; placeholderText: "Dish name" }
                        Action { text: "Choose dish photo"; onClicked: choose(-1) }
                    }
                }
                Field { id: source; placeholderText: "Original video link (optional)" }
                Field { id: author; placeholderText: "Creator" }
                RowLayout {
                    Hint { text: "Servings" }
                    SpinBox { id: portion; from: 0; to: 9999; editable: true }
                    Field { id: timing; placeholderText: "Time, e.g. 25 min" }
                }
                Hint { text: "Use 0 for an unknown yield. You can scale by batch." }
                Heading { text: "Ingredients"; font.pixelSize: 24 }
                Hint { Layout.fillWidth: true; text: "Select an ingredient below the list to choose its photo." }
                Area {
                    id: ingredients
                    placeholderText: "One per line, e.g. 1½ cups flour"
                    onTextChanged: {
                        let old = lines(previous)
                        let next = lines(text)
                        if (old.length !== next.length)
                            pictures = next.map(s => pictures[old.indexOf(s)] || "")
                        previous = text
                    }
                    property string previous: ""
                }
                Flow {
                    Layout.fillWidth: true
                    spacing: 6
                    Repeater {
                        model: lines(ingredients.text)
                        delegate: Action {
                            required property int index
                            required property string modelData
                            text: (pictures[index] ? "✓  " : "+  ") + modelData.slice(0,21)
                            onClicked: choose(index)
                        }
                    }
                }
                Heading { text: "Method"; font.pixelSize: 24 }
                Area { id: method; placeholderText: "One step per line" }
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
                Heading { text: "Source text"; font.pixelSize: 25 }
                Hint { Layout.fillWidth: true; text: "Check quantities against the original. Paste a caption here to fill the recipe." }
                Action {
                    text: "Extract from text"
                    onClicked: {
                        let result = library.parseText(original.text)
                        if (!result.ingredients && !result.steps) { notify("Add Ingredients and Instructions headings to the text."); return }
                        if (result.ingredients) ingredients.text = result.ingredients
                        if (result.steps) method.text = result.steps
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
                    Hint { text: [dish.creator,dish.time].filter(Boolean).join("   •   "); textFormat: Text.PlainText; Layout.fillWidth: true }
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
                Layout.bottomMargin: 40
                spacing: 35
                ColumnLayout {
                    Layout.preferredWidth: 350
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 13
                    Heading { text: "Ingredients"; font.pixelSize: 28 }
                    RowLayout {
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
                    }
                    Repeater {
                        model: library.portions(dish.ingredients || "", servings.value, dish.servings || 1)
                        RowLayout {
                            required property string modelData
                            required property int index
                            Layout.fillWidth: true
                            Picture {
                                path: (dish.pictures || [])[index] || ""
                                visible: !!path
                                Layout.preferredWidth: 54; Layout.preferredHeight: 54
                                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: { preview = dish.pictures[index]; viewer.open() } }
                            }
                            CheckBox {
                                id: ingredient
                                Layout.fillWidth: true
                                contentItem: Text {
                                    leftPadding: ingredient.indicator.width + 9
                                    text: modelData; textFormat: Text.PlainText; wrapMode: Text.Wrap
                                    color: ingredient.checked ? muted : ink
                                    font.pixelSize: 16
                                    font.strikeout: ingredient.checked
                                }
                            }
                        }
                    }
                }
                ColumnLayout {
                    Layout.preferredWidth: 510
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignTop
                    spacing: 18
                    Heading { text: "Method"; font.pixelSize: 28 }
                    Repeater {
                        model: lines(dish.steps)
                        RowLayout {
                            required property string modelData
                            required property int index
                            spacing: 15
                            Layout.fillWidth: true
                            Rectangle {
                                width: 31; height: 31; radius: 16; color: "#e9ebdb"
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
                    Heading { visible: !!dish.notes; text: "Notes"; font.pixelSize: 24 }
                    Hint { text: dish.notes || ""; textFormat: Text.PlainText; Layout.fillWidth: true }
                }
            }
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
        anchors.centerIn: parent
        modal: true
        width: Math.min(app.width - 50, 565)
        padding: 25
        background: Rectangle { color: "#faf8f1"; radius: 18 }
    }
    Sheet {
        id: importer
        onOpened: link.forceActiveFocus()
        ColumnLayout {
            width: parent.width
            spacing: 16
            Heading { text: "Import a recipe" }
            Field { id: link; placeholderText: "Paste a YouTube or Instagram link"; onAccepted: importLink("") }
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
    FileDialog {
        id: imageFile
        nameFilters: ["Photos (*.jpg *.jpeg *.webp *.png)"]
        onAccepted: setPicture(selectedFile.toString())
    }
    Sheet {
        id: gallery
        ColumnLayout {
            width: parent.width
            spacing: 15
            Heading { text: picking < 0 ? "Dish photo" : "Ingredient photo" }
            GridView {
                id: galleryGrid
                Layout.fillWidth: true
                Layout.preferredHeight: Math.min(320, contentHeight)
                clip: true
                cellWidth: width/3; cellHeight: 110
                model: (cover ? [cover] : []).concat(frames)
                delegate: Picture {
                    required property string modelData
                    path: modelData; width: galleryGrid.cellWidth-7; height: 103
                    MouseArea { anchors.fill: parent; onClicked: setPicture(modelData) }
                }
            }
            RowLayout {
                Action { text: "Choose file…"; primary: true; onClicked: imageFile.open() }
                Action { text: "Clear photo"; onClicked: setPicture("") }
            }
        }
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
