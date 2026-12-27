package ru.radiomedved.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Podcasts
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmTextSub

private data class BottomTab(
    val route: String,
    val label: String,
    val icon: ImageVector,
)

private val BOTTOM_TABS = listOf(
    BottomTab("home", "Главная", Icons.Rounded.Home),
    BottomTab("history", "История", Icons.Rounded.History),
    BottomTab("podcasts", "Подкасты", Icons.Rounded.Podcasts),
    BottomTab("search", "Поиск", Icons.Rounded.Search),
    BottomTab("profile", "Профиль", Icons.Rounded.Person),
)

@Composable
fun RadioMedvedApp(container: AppContainer) {
    val navController = rememberNavController()
    val backStackEntry by navController.currentBackStackEntryAsState()
    val currentRoute = backStackEntry?.destination?.route
    val playback by container.playback.state.collectAsStateWithLifecycle()
    var showAuth by rememberSaveable { mutableStateOf(false) }
    val context = LocalContext.current

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        val permissionLauncher = rememberLauncherForActivityResult(
            ActivityResultContracts.RequestPermission(),
        ) { }
        LaunchedEffect(Unit) {
            if (ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
            ) {
                runCatching { permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS) }
            }
        }
    }

    val showBottomNav = currentRoute in BOTTOM_TABS.map { it.route }

    Scaffold(
        containerColor = Color.Transparent,
        bottomBar = {
            Column(
                modifier = Modifier
                    .navigationBarsPadding()
                    .then(Modifier),
            ) {
                if (currentRoute != "player") {
                    MiniPlayerBar(
                        state = playback,
                        controller = container.playback,
                        onOpen = {
                            if (currentRoute != "player") navController.navigate("player")
                        },
                    )
                }
                if (showBottomNav) {
                    NavigationBar(
                        containerColor = RmBgElev,
                        tonalElevation = 0.dp,
                        windowInsets = WindowInsets(0, 0, 0, 0),
                    ) {
                        BOTTOM_TABS.forEach { tab ->
                            val selected = currentRoute == tab.route
                            NavigationBarItem(
                                selected = selected,
                                onClick = {
                                    if (!selected) {
                                        navController.navigate(tab.route) {
                                            popUpTo(navController.graph.findStartDestination().id) {
                                                saveState = true
                                            }
                                            launchSingleTop = true
                                            restoreState = true
                                        }
                                    }
                                },
                                icon = { Icon(tab.icon, contentDescription = tab.label) },
                                label = {
                                    Text(
                                        text = tab.label,
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                    )
                                },
                                colors = NavigationBarItemDefaults.colors(
                                    selectedIconColor = RmOrange,
                                    selectedTextColor = RmOrange,
                                    indicatorColor = RmOrange.copy(alpha = 0.14f),
                                    unselectedIconColor = RmTextSub,
                                    unselectedTextColor = RmTextSub,
                                ),
                            )
                        }
                    }
                }
            }
        },
    ) { innerPadding ->
        RmRootBackground {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(bottom = innerPadding.calculateBottomPadding()),
            ) {
                NavHost(
                    navController = navController,
                    startDestination = "home",
                    modifier = Modifier.fillMaxSize(),
                ) {
                    composable("home") {
                        HomeScreen(
                            container = container,
                            navController = navController,
                            onRequestAuth = { showAuth = true },
                        )
                    }
                    composable("history") {
                        HistoryScreen(container, navController)
                    }
                    composable("podcasts") {
                        PodcastsScreen(container, navController)
                    }
                    composable("search") {
                        SearchScreen(container, navController)
                    }
                    composable("profile") {
                        ProfileScreen(container, navController, onRequestAuth = { showAuth = true })
                    }
                    composable("chart") {
                        ChartScreen(container, navController)
                    }
                    composable("new") {
                        NewScreen(container, navController)
                    }
                    composable("favorites") {
                        FavoritesScreen(container, navController, onRequestAuth = { showAuth = true })
                    }
                    composable("test") {
                        TestScreen(container, navController, onRequestAuth = { showAuth = true })
                    }
                    composable("equalizer") {
                        EqualizerScreen(container, navController)
                    }
                    composable("player") {
                        PlayerScreen(container, navController)
                    }
                    composable("about") {
                        AboutScreen(container, navController)
                    }
                    composable(
                        route = "track/{id}",
                        arguments = listOf(navArgument("id") { type = NavType.IntType }),
                    ) { entry ->
                        val id = entry.arguments?.getInt("id") ?: 0
                        TrackDetailScreen(
                            container = container,
                            navController = navController,
                            trackId = id,
                            onRequestAuth = { showAuth = true },
                        )
                    }
                    composable(
                        route = "podcast/{id}",
                        arguments = listOf(navArgument("id") { type = NavType.StringType }),
                    ) { entry ->
                        val id = entry.arguments?.getString("id").orEmpty()
                        PodcastDetailScreen(
                            container = container,
                            navController = navController,
                            podcastId = id,
                        )
                    }
                }
            }
        }
    }

    AuthDialog(
        visible = showAuth,
        container = container,
        onDismiss = { showAuth = false },
    )
}
