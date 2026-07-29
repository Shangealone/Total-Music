allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

val newBuildDir: Directory = rootProject.layout.buildDirectory.dir("../../build").get()
rootProject.layout.buildDirectory.value(newBuildDir)

subprojects {
    val newSubprojectBuildDir: Directory = newBuildDir.dir(project.name)
    project.layout.buildDirectory.value(newSubprojectBuildDir)
}

subprojects {
    plugins.withId("com.android.library") {
        val androidExt = extensions.getByType(com.android.build.gradle.LibraryExtension::class.java)
        if (androidExt.namespace == null) {
            val manifestFile = file("src/main/AndroidManifest.xml")
            var pkgName: String? = null
            if (manifestFile.exists()) {
                val manifestContent = manifestFile.readText()
                val match = Regex("""package\s*=\s*"([^"]+)"""").find(manifestContent)
                if (match != null) {
                    pkgName = match.groupValues[1]
                }
            }
            androidExt.namespace = pkgName ?: "com.plugin.${name.replace('-', '_')}"
        }
    }
    plugins.withId("com.android.application") {
        val androidExt = extensions.getByType(com.android.build.gradle.AppExtension::class.java)
        if (androidExt.namespace == null) {
            androidExt.namespace = "com.app.${name.replace('-', '_')}"
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}