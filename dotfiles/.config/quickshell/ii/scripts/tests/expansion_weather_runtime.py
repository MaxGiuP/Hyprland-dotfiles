from expansion_markets_runtime import run
run('''
 Window {visible:true;width:400;height:400;SidebarWeatherCard {id:card;anchors.fill:parent}}
 Timer {interval:200;running:true;onTriggered:{
 if(Weather.calls!==0)throw Error("extra poller");
 if(card.forecast.length!==3||card.conditions(3).label!=="Overcast")throw Error("forecast mapping");
 if(find(card,"weatherTemperature").text!=="12°C")throw Error("weather temperature");
 find(card,"weatherSettings").clicked();if(GlobalStates.page!==7||GlobalStates.sub!==1)throw Error("weather settings route");
 Weather.data={temp:"--",hourly:[]};if(card.available)throw Error("false weather success");
 console.log("EXPANSION_PASS weather");Qt.quit();}}
''',weather=True)
