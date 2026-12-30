extends RefCounted
## Copy this file to online_config.gd, which git ignores, and fill in the web app
## settings of your own Firebase project. See "Best times online" in the README.

const FIREBASE := {
	"apiKey": "",
	"authDomain": "your-project.firebaseapp.com",
	"projectId": "your-project",
	"storageBucket": "your-project.firebasestorage.app",
	"messagingSenderId": "",
	"appId": "",
	"measurementId": "",
	# Where your Cloud Functions run. The add-on needs it to build their address.
	"functionsGeoZone": "us-central1"
}
