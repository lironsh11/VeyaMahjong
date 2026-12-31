// Godot glue for the `LiShiNotifications` singleton (iOS UNUserNotificationCenter).

#pragma once

#include "core/object/class_db.h"
#include "core/object/object.h"

class LiShiNotifications : public Object {
	GDCLASS(LiShiNotifications, Object);

	static LiShiNotifications *singleton;

protected:
	static void _bind_methods();

public:
	static LiShiNotifications *get_singleton();

	void request_permission();
	void schedule(int64_t p_id, const String &p_tag, int64_t p_delay_sec, const String &p_title, const String &p_body);
	void cancel_all();
	bool request_review();

	LiShiNotifications();
	~LiShiNotifications();
};
