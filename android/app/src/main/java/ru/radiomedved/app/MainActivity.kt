package ru.radiomedved.app

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import ru.radiomedved.app.ui.RadioMedvedApp
import ru.radiomedved.app.ui.theme.RadioMedvedTheme

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        val container = (application as RadioApp).container
        setContent {
            RadioMedvedTheme {
                RadioMedvedApp(container)
            }
        }
    }
}
