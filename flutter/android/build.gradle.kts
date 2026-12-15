import com.android.build.api.dsl.LibraryExtension

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory =
    rootProject.layout.buildDirectory
        .dir("../../build")
        .get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    plugins.withId("com.android.library") {
        extensions.configure<LibraryExtension> {
            compileSdk = 35
        }
        dependencies.add("implementation", "androidx.concurrent:concurrent-futures:1.2.0")
    }
    plugins.withId("com.android.application") {
        dependencies.add("implementation", "androidx.concurrent:concurrent-futures:1.2.0")
    }
}

// tflite_flutter 0.11.0 (packages/ai_engine) is older than this Android
// setup (AGP 9). Three fixes so it builds; only its own settings change,
// except the TF Lite version, which every module must agree on.
// Its Kotlin target: it compiles Java for 1.8 but not Kotlin.
subprojects {
    // TF Lite 2.11 (what the plugin asks for) has the same namespace in 3
    // libraries, which AGP 9 refuses. 2.16.1 is the last TF Lite release.
    // (Every module, because the app module picks the final versions.)
    configurations.configureEach {
        resolutionStrategy.eachDependency {
            if (requested.group == "org.tensorflow" && requested.name.startsWith("tensorflow-lite")) {
                useVersion("2.16.1")
            }
        }
    }
    if (name == "tflite_flutter") {
        // The plugin sets compileSdkVersion 31 itself, after the compileSdk = 35
        // above, and today's AndroidX needs 34+. Set it again once it is read.
        afterEvaluate {
            extensions.configure<LibraryExtension> { compileSdk = 35 }
        }
        plugins.withId("org.jetbrains.kotlin.android") {
            tasks.withType<org.jetbrains.kotlin.gradle.tasks.KotlinCompile>().configureEach {
                compilerOptions {
                    jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_1_8)
                }
            }
        }
    }
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}