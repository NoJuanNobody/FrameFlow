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
    // Register before evaluationDependsOn. That call evaluates :app, which
    // re-enters plugin projects; afterEvaluate must already be queued or
    // Gradle rejects it. Plugins that still compile against API 34/35 fail
    // the AAR metadata check once a dependency requires 36.
    val liftCompileSdk = {
        extensions.findByType(com.android.build.gradle.LibraryExtension::class.java)?.apply {
            compileSdk = 36
        }
    }
    if (state.executed) {
        liftCompileSdk()
    } else {
        afterEvaluate { liftCompileSdk() }
    }
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
