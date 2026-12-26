package com.oliververnoum.undertaleport;

import java.util.*;
import org.json.*;

/** Moods.swift: what the menus say about what the player did, the first line whose conditions are all true and that has rested long enough. */
final class Moods {
    /** `said`: when each line was said, which this changes. Null = there is nothing to say. */
    static String say(JSONArray moods, String page, Map<String, Integer> state, JSONObject said, int today) {
        for (int i = 0; i < moods.length(); i++) {
            JSONObject mood = moods.optJSONObject(i), when = mood.optJSONObject("when");
            String text = mood.optString("text");
            boolean fits = mood.optString("page").equals(page) && today - said.optInt(text, -1000) >= mood.optInt("rest");
            for (Iterator<String> names = when.keys(); fits && names.hasNext();) {
                String name = names.next();
                Integer value = state.get(name);
                fits = value != null && value >= when.optJSONArray(name).optInt(0) && value <= when.optJSONArray(name).optInt(1);
            }
            if (!fits) continue;
            try { said.put(text, today); } catch (JSONException e) { throw new IllegalStateException(e); }
            return text;
        }
        return null;
    }
}
