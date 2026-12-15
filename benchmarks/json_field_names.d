/+ dub.sdl:
	name "json_field_names"
	dependency "vibe-serialization" path="../"
+/
// Run: dub run --single benchmarks/json_field_names.d -b release
// With names: same command plus --d-version=VibeJsonFieldNames
module json_field_names;

import core.memory : GC;
import std.algorithm : sort;
import std.array : appender;
import std.datetime.stopwatch : StopWatch, AutoStart;
import std.stdio : writefln, writeln;
import vibe.data.json;

enum nested = `{"name":"alpha","type":"x","number":3,"tags":["a","b"],"visibility":{"team":"t","isPublic":true}}`;

string makeLarge()
{
	auto result = appender!string;
	result.put(`{"items":[`);
	foreach (index; 0 .. 50)
	{
		if (index) result.put(",");
		result.put(nested);
	}
	result.put("]}");
	return result.data;
}

/// Reads every leaf so the cost of indexing by name shows up.
size_t readLeaves(const Json json)
{
	size_t count;
	final switch (json.type)
	{
		case Json.Type.object:
			foreach (string key, value; json)
				count += readLeaves(value);
			return count;
		case Json.Type.array:
			foreach (value; json)
				count += readLeaves(value);
			return count;
		case Json.Type.undefined, Json.Type.null_, Json.Type.bool_,
				Json.Type.int_, Json.Type.bigInt, Json.Type.float_, Json.Type.string:
			return 1;
	}
}

struct Scenario { string name; string source; bool access; }

void measure(Scenario scenario)
{
	enum warmUp = 2_000, iterations = 20_000;
	size_t sink;

	void run()
	{
		auto json = parseJsonString(scenario.source);
		sink += scenario.access ? readLeaves(json) : json.length;
	}

	foreach (_; 0 .. warmUp) run();

	auto samples = new long[iterations];
	size_t allocated;
	size_t collections;
	long collectionNs;

	static if (__traits(hasMember, GC, "profileStats"))
		auto statsBefore = GC.profileStats();
	static if (__traits(hasMember, GC, "stats"))
		auto bytesBefore = GC.stats().allocatedInCurrentThread;

	foreach (index; 0 .. iterations)
	{
		auto timer = StopWatch(AutoStart.yes);
		run();
		samples[index] = timer.peek.total!"nsecs";
	}

	static if (__traits(hasMember, GC, "stats"))
		allocated = (GC.stats().allocatedInCurrentThread - bytesBefore) / iterations;
	static if (__traits(hasMember, GC, "profileStats"))
	{
		auto statsAfter = GC.profileStats();
		collections = statsAfter.numCollections - statsBefore.numCollections;
		collectionNs = (statsAfter.totalCollectionTime - statsBefore.totalCollectionTime).total!"nsecs";
	}

	samples.sort();
	writefln("%-14s %10d %12d %8d %12.2f", scenario.name, samples[$ / 2], allocated,
		collections, collectionNs / 1_000_000.0);
	if (sink == 0) writeln("unreachable");
}

void main()
{
	writefln("%-14s %10s %12s %8s %12s", "scenario", "median ns", "bytes/parse", "GCs", "GC time ms");
	measure(Scenario("flat", `{"a":1,"b":"two","c":true}`, false));
	measure(Scenario("nested", nested, false));
	measure(Scenario("large", makeLarge, false));
	measure(Scenario("flat+access", `{"a":1,"b":"two","c":true}`, true));
	measure(Scenario("nested+access", nested, true));
	measure(Scenario("large+access", makeLarge, true));
}
