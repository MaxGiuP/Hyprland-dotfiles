pragma Singleton
import QtQuick
QtObject {
 property bool enabled: false
 property var calls: []
 property var results: []
 function query(text) {calls=calls.concat([text]); if(!text)results=[];}
}
