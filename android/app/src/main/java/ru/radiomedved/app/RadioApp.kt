package ru.radiomedved.app

import android.app.Application

class RadioApp : Application() {
    lateinit var container: AppContainer
        private set

    override fun onCreate() {
        super.onCreate()
        container = AppContainer(this)
    }

    override fun onTerminate() {
        if (::container.isInitialized) {
            container.lanSync.stop()
            container.cast.release()
        }
        super.onTerminate()
    }
}
