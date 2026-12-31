#include "lishi_notifications.h"

#include "core/config/engine.h"

// Implemented in Swift (native/notifications/ios/pod/Sources/LiShiNotificationsBridge.swift) via @_cdecl.
extern "C" {
typedef void (*lishi_notif_callback)(bool granted);
void lishi_notif_set_permission_callback(lishi_notif_callback cb);
void lishi_notif_request_permission(void);
void lishi_notif_schedule(int32_t id, const char *tag, int32_t delay_sec, const char *title, const char *body);
void lishi_notif_cancel_all(void);
bool lishi_notif_request_review(void);
}

LiShiNotifications *LiShiNotifications::singleton = nullptr;

static void lishi_notifications_on_permission(bool p_granted) {
	LiShiNotifications *notif = LiShiNotifications::get_singleton();
	if (notif == nullptr) {
		return;
	}
	notif->emit_signal(SNAME("permission_result"), p_granted);
}

LiShiNotifications *LiShiNotifications::get_singleton() {
	return singleton;
}

void LiShiNotifications::_bind_methods() {
	ClassDB::bind_method(D_METHOD("request_permission"), &LiShiNotifications::request_permission);
	ClassDB::bind_method(D_METHOD("schedule", "id", "tag", "delay_sec", "title", "body"), &LiShiNotifications::schedule);
	ClassDB::bind_method(D_METHOD("cancel_all"), &LiShiNotifications::cancel_all);
	ClassDB::bind_method(D_METHOD("request_review"), &LiShiNotifications::request_review);

	ADD_SIGNAL(MethodInfo("permission_result", PropertyInfo(Variant::BOOL, "granted")));
}

void LiShiNotifications::request_permission() {
	lishi_notif_request_permission();
}

void LiShiNotifications::schedule(int64_t p_id, const String &p_tag, int64_t p_delay_sec, const String &p_title, const String &p_body) {
	lishi_notif_schedule((int32_t)p_id, p_tag.utf8().get_data(), (int32_t)p_delay_sec, p_title.utf8().get_data(), p_body.utf8().get_data());
}

void LiShiNotifications::cancel_all() {
	lishi_notif_cancel_all();
}

bool LiShiNotifications::request_review() {
	return lishi_notif_request_review();
}

LiShiNotifications::LiShiNotifications() {
	ERR_FAIL_COND(singleton != nullptr);
	singleton = this;
	lishi_notif_set_permission_callback(&lishi_notifications_on_permission);
}

LiShiNotifications::~LiShiNotifications() {
	lishi_notif_set_permission_callback(nullptr);
	if (singleton == this) {
		singleton = nullptr;
	}
}

static LiShiNotifications *lishi_notifications_plugin = nullptr;

void lishi_notifications_init() {
	lishi_notifications_plugin = memnew(LiShiNotifications);
	Engine::get_singleton()->add_singleton(Engine::Singleton("LiShiNotifications", lishi_notifications_plugin));
}

void lishi_notifications_deinit() {
	if (lishi_notifications_plugin != nullptr) {
		memdelete(lishi_notifications_plugin);
		lishi_notifications_plugin = nullptr;
	}
}
