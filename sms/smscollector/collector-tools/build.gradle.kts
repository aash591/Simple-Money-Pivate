plugins { application }
application { mainClass = "com.aash591.collector.Collector" }
java { sourceCompatibility = JavaVersion.VERSION_17; targetCompatibility = JavaVersion.VERSION_17 }
dependencies { implementation("net.lingala.zip4j:zip4j:2.11.6") }

tasks.register<JavaExec>("selfTest") {
 dependsOn(tasks.testClasses)
 classpath = sourceSets.test.get().runtimeClasspath
 mainClass = "com.aash591.collector.EnvelopeTest"
}
