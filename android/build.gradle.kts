allprojects {
    repositories {
        maven {
            // Google's mirror of Maven Central: repo.maven.apache.org throttles
            // this runner, so Central is asked here first.
            url = uri("https://maven-central.storage-download.googleapis.com/maven2/")
        }
        maven {
            // Flutter's engine artifacts live here, not on Maven Central. With
            // this block listed explicitly Gradle fell through to Central for
            // io.flutter:x86_64_debug and a 429 stopped the emulator build.
            url = uri("https://storage.googleapis.com/download.flutter.io")
        }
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
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
