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
// Some older plugins (for example thermal_printer) do not declare a namespace
// in their own build file, which the new Android Gradle Plugin requires.
// Use the package name from the plugin's AndroidManifest.xml for them.
subprojects {
    pluginManager.withPlugin("com.android.library") {
        val androidExt = project.extensions.findByName("android") ?: return@withPlugin
        val getter = androidExt.javaClass.methods
            .firstOrNull { it.name == "getNamespace" && it.parameterCount == 0 }
        val setter = androidExt.javaClass.methods
            .firstOrNull { it.name == "setNamespace" && it.parameterCount == 1 }
        if (getter != null && setter != null && getter.invoke(androidExt) == null) {
            val manifest = project.file("src/main/AndroidManifest.xml")
            val manifestPackage = if (manifest.exists()) {
                Regex("package=\"([^\"]+)\"").find(manifest.readText())?.groupValues?.get(1)
            } else {
                null
            }
            setter.invoke(androidExt, manifestPackage ?: project.group.toString())
        }
    }
}

// Old plugins also keep an old compileSdk (thermal_printer uses 33), but the
// androidx libraries they use need 34 or higher. Raise it for library plugins.
subprojects {
    afterEvaluate {
        if (project.plugins.hasPlugin("com.android.library")) {
            val androidExt = project.extensions.findByName("android")
            if (androidExt != null) {
                val methods = androidExt.javaClass.methods
                val getter = methods.firstOrNull { it.name == "getCompileSdk" && it.parameterCount == 0 }
                val setter = methods.firstOrNull { it.name == "setCompileSdk" && it.parameterCount == 1 }
                val legacy = methods.firstOrNull { it.name == "compileSdkVersion" && it.parameterCount == 1 && it.parameterTypes[0] == Int::class.javaPrimitiveType }
                val current = (getter?.invoke(androidExt) as? Int) ?: 0
                if (current < 37) {
                    if (setter != null) setter.invoke(androidExt, 37) else legacy?.invoke(androidExt, 37)
                }
            }
        }
    }
}

subprojects {
    project.evaluationDependsOn(":app")
}

tasks.register<Delete>("clean") {
    delete(rootProject.layout.buildDirectory)
}
