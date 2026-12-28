package ru.radiomedved.app.ui

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.GraphicEq
import androidx.compose.material.icons.rounded.History
import androidx.compose.material.icons.rounded.Home
import androidx.compose.material.icons.rounded.Info
import androidx.compose.material.icons.rounded.Person
import androidx.compose.material.icons.rounded.Podcasts
import androidx.compose.material.icons.rounded.Search
import androidx.compose.material.icons.rounded.Tune
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.NavigationRailItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.navigation.NavHostController
import androidx.navigation.NavGraph.Companion.findStartDestination
import androidx.navigation.NavType
import androidx.navigation.compose.NavHost
import androidx.navigation.compose.composable
import androidx.navigation.compose.currentBackStackEntryAsState
import androidx.navigation.compose.rememberNavController
import androidx.navigation.navArgument
import kotlinx.coroutines.delay
import ru.radiomedved.app.AppContainer
import ru.radiomedved.app.ui.theme.RmBgElev
import ru.radiomedved.app.ui.theme.RmBorder
import ru.radiomedved.app.ui.theme.RmOrange
import ru.radiomedved.app.ui.theme.RmText
import ru.radiomedved.app.ui.theme.RmTextSub

private data class RmTab(
    val route: String,
    val label: String,
    val icon: ImageVector,
)

private val RM_TABS = listOf(
    RmTab("home", "Главная", Icons.Rounded.Home),
    RmTab("history", "История", Icons.Rounded.History),
    RmTab("podcasts", "Подкасты", Icons.Rounded.Podcasts),
    RmTab("search", "Поиск", Icons.Rounded.Search),
    RmTab("profile", "Профиль", Icons.Rounded.Person),
)

@Composable
fun RadioMedvedApp(container: AppContainer) {
    val baseWindow = rememberRmWindowInfo()
    val density = LocalDensity.current
    val tvFontScale = if (baseWindow.isTv) maxOf(baseWindow.fontScale, 1.15f) else baseWindow.fontScale
    val window = if (baseWindow.isTv && tvFontScale != baseWindow.fontScale) {
        baseWindow.copy(fontScale = tvFontScale)
    } else {
        baseWindow
    }
    CompositionLocalProvider(
        LocalRmWindowInfo provides window,
        LocalDensity provides Density(density.density, tvFontScale),
    ) {
        RadioMedvedAppContent(container, window)
    }
}

@Composable
private fun RadioMedvedAppContent(container: AppContainer, window: RmWindowInfo) {
    val navController = rememberNavController()
    val backStackEntry by navController.currentBackStackEntryAsState()
    val currentRoute = backStackEntry?.destination?.route
    val playback by container.playback.state.collectAsStateWithLifecycle()
    var showAuth by rememberSaveable { mutableStateOf(false) }
    val context = LocalContext.current

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU && !window.isTv) {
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

    val showBottomNav = currentRoute in RM_TABS.map { it.route }
    val selectTab: (RmTab) -> Unit = { tab ->
        val selected = currentRoute == tab.route
        if (!selected) {
            navController.navigate(tab.route) {
                popUpTo(navController.graph.findStartDestination().id) {
                    saveState = true
                }
                launchSingleTop = true
                restoreState = true
            }
        }
    }

    if (window.mode == RmDeviceMode.PHONE) {
        Scaffold(
            containerColor = Color.Transparent,
            bottomBar = {
                Column(modifier = Modifier.navigationBarsPadding()) {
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
                            RM_TABS.forEach { tab ->
                                val selected = currentRoute == tab.route
                                NavigationBarItem(
                                    selected = selected,
                                    onClick = { selectTab(tab) },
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
                    RmNavHost(container, navController, onRequestAuth = { showAuth = true })
                }
            }
        }
    } else {
        val maxContentWidth = if (window.isTv) 1120.dp else 1040.dp
        val overscanH = if (window.isTv) 28.dp else 0.dp
        val overscanV = if (window.isTv) 16.dp else 0.dp
        Scaffold(containerColor = Color.Transparent) { innerPadding ->
            RmRootBackground {
                Row(
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(innerPadding)
                        .padding(horizontal = overscanH, vertical = overscanV),
                ) {
                    if (window.isTv) {
                        TvNavigationPanel(
                            currentRoute = currentRoute,
                            onTab = selectTab,
                            onEqualizer = { navController.navigate("equalizer") },
                            onPlayer = { navController.navigate("player") },
                            onAbout = { navController.navigate("about") },
                        )
                    } else {
                        TabletNavigationRail(
                            currentRoute = currentRoute,
                            onTab = selectTab,
                            onEqualizer = { navController.navigate("equalizer") },
                        )
                    }
                    Spacer(Modifier.width(if (window.isTv) 14.dp else 0.dp))
                    Column(modifier = Modifier.weight(1f).fillMaxHeight()) {
                        Box(
                            modifier = Modifier.weight(1f).fillMaxWidth(),
                            contentAlignment = Alignment.TopCenter,
                        ) {
                            RmNavHost(
                                container = container,
                                navController = navController,
                                onRequestAuth = { showAuth = true },
                                modifier = Modifier
                                    .fillMaxHeight()
                                    .widthIn(max = maxContentWidth)
                                    .fillMaxWidth(),
                            )
                        }
                        if (currentRoute != "player") {
                            Box(
                                modifier = Modifier.fillMaxWidth(),
                                contentAlignment = Alignment.Center,
                            ) {
                                MiniPlayerBar(
                                    state = playback,
                                    controller = container.playback,
                                    onOpen = {
                                        if (currentRoute != "player") navController.navigate("player")
                                    },
                                    modifier = Modifier
                                        .widthIn(max = maxContentWidth)
                                        .fillMaxWidth()
                                        .padding(horizontal = if (window.isTv) 0.dp else 12.dp, vertical = 6.dp),
                                )
                            }
                        }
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

@Composable
private fun TabletNavigationRail(
    currentRoute: String?,
    onTab: (RmTab) -> Unit,
    onEqualizer: () -> Unit,
) {
    NavigationRail(
        modifier = Modifier
            .fillMaxHeight()
            .width(96.dp)
            .border(1.dp, RmBorder),
        containerColor = RmBgElev,
        windowInsets = WindowInsets(0, 0, 0, 0),
    ) {
        Spacer(Modifier.height(10.dp))
        ChannelCover(logoUrl = null, channelId = "medved", size = 42.dp)
        Spacer(Modifier.height(8.dp))
        RM_TABS.forEach { tab ->
            val selected = currentRoute == tab.route
            NavigationRailItem(
                selected = selected,
                onClick = { onTab(tab) },
                icon = { Icon(tab.icon, contentDescription = tab.label, modifier = Modifier.size(24.dp)) },
                label = {
                    Text(
                        text = tab.label,
                        fontSize = 11.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                },
                colors = NavigationRailItemDefaults.colors(
                    selectedIconColor = RmOrange,
                    selectedTextColor = RmOrange,
                    indicatorColor = RmOrange.copy(alpha = 0.14f),
                    unselectedIconColor = RmTextSub,
                    unselectedTextColor = RmTextSub,
                ),
            )
        }
        Spacer(Modifier.weight(1f))
        NavigationRailItem(
            selected = currentRoute == "equalizer",
            onClick = onEqualizer,
            icon = { Icon(Icons.Rounded.GraphicEq, contentDescription = "Эквалайзер", modifier = Modifier.size(24.dp)) },
            label = { Text("Эквалайзер", fontSize = 10.sp, fontWeight = FontWeight.SemiBold, maxLines = 1) },
            colors = NavigationRailItemDefaults.colors(
                selectedIconColor = RmOrange,
                selectedTextColor = RmOrange,
                indicatorColor = RmOrange.copy(alpha = 0.14f),
                unselectedIconColor = RmTextSub,
                unselectedTextColor = RmTextSub,
            ),
        )
        Spacer(Modifier.height(10.dp))
    }
}

@Composable
private fun TvNavigationPanel(
    currentRoute: String?,
    onTab: (RmTab) -> Unit,
    onEqualizer: () -> Unit,
    onPlayer: () -> Unit,
    onAbout: () -> Unit,
) {
    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        delay(120)
        runCatching { firstFocus.requestFocus() }
    }
    Column(
        modifier = Modifier
            .fillMaxHeight()
            .width(236.dp)
            .clip(RoundedCornerShape(22.dp))
            .background(RmBgElev)
            .border(1.dp, RmBorder, RoundedCornerShape(22.dp))
            .padding(horizontal = 12.dp, vertical = 12.dp),
    ) {
        Row(
            modifier = Modifier.fillMaxWidth().padding(horizontal = 6.dp, vertical = 2.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            ChannelCover(logoUrl = null, channelId = "medved", size = 38.dp)
            Spacer(Modifier.width(9.dp))
            Column {
                Text(
                    text = "RADIO MEDVED",
                    color = RmText,
                    fontWeight = FontWeight.Black,
                    fontSize = 15.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text("Android TV", color = RmOrange, fontSize = 11.sp, fontWeight = FontWeight.Bold)
            }
        }
        Spacer(Modifier.height(8.dp))
        RM_TABS.forEachIndexed { index, tab ->
            TvNavItem(
                label = tab.label,
                icon = tab.icon,
                selected = currentRoute == tab.route,
                onClick = { onTab(tab) },
                modifier = if (index == 0) Modifier.focusRequester(firstFocus) else Modifier,
            )
            Spacer(Modifier.height(4.dp))
        }
        Spacer(Modifier.weight(1f))
        TvNavItem(
            label = "Эквалайзер",
            icon = Icons.Rounded.GraphicEq,
            selected = currentRoute == "equalizer",
            onClick = onEqualizer,
        )
        Spacer(Modifier.height(4.dp))
        TvNavItem(
            label = "Плеер",
            icon = Icons.Rounded.Tune,
            selected = currentRoute == "player",
            onClick = onPlayer,
        )
        Spacer(Modifier.height(4.dp))
        TvNavItem(
            label = "О проекте",
            icon = Icons.Rounded.Info,
            selected = currentRoute == "about",
            onClick = onAbout,
        )
    }
}

@Composable
private fun TvNavItem(
    label: String,
    icon: ImageVector,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(16.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(46.dp)
            .clip(shape)
            .background(if (selected) RmOrange.copy(alpha = 0.16f) else Color.Transparent)
            .rmFocusRing(shape, color = if (selected) RmText else RmOrange)
            .selectable(selected = selected, role = Role.Tab, onClick = onClick)
            .padding(horizontal = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            imageVector = icon,
            contentDescription = null,
            tint = if (selected) RmOrange else RmTextSub,
            modifier = Modifier.size(22.dp),
        )
        Spacer(Modifier.width(12.dp))
        Text(
            text = label,
            color = if (selected) RmText else RmTextSub,
            fontWeight = if (selected) FontWeight.ExtraBold else FontWeight.SemiBold,
            fontSize = 14.sp,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun RmNavHost(
    container: AppContainer,
    navController: NavHostController,
    onRequestAuth: () -> Unit,
    modifier: Modifier = Modifier,
) {
    NavHost(
        navController = navController,
        startDestination = "home",
        modifier = modifier.fillMaxSize(),
    ) {
        composable("home") {
            HomeScreen(container = container, navController = navController, onRequestAuth = onRequestAuth)
        }
        composable("history") { HistoryScreen(container, navController) }
        composable("podcasts") { PodcastsScreen(container, navController) }
        composable("search") { SearchScreen(container, navController) }
        composable("profile") { ProfileScreen(container, navController, onRequestAuth = onRequestAuth) }
        composable("chart") { ChartScreen(container, navController) }
        composable("new") { NewScreen(container, navController) }
        composable("favorites") { FavoritesScreen(container, navController, onRequestAuth = onRequestAuth) }
        composable("test") { TestScreen(container, navController, onRequestAuth = onRequestAuth) }
        composable("equalizer") { EqualizerScreen(container, navController) }
        composable("player") { PlayerScreen(container, navController) }
        composable("about") { AboutScreen(container, navController) }
        composable(
            route = "track/{id}",
            arguments = listOf(navArgument("id") { type = NavType.IntType }),
        ) { entry ->
            val id = entry.arguments?.getInt("id") ?: 0
            TrackDetailScreen(
                container = container,
                navController = navController,
                trackId = id,
                onRequestAuth = onRequestAuth,
            )
        }
        composable(
            route = "podcast/{id}",
            arguments = listOf(navArgument("id") { type = NavType.StringType }),
        ) { entry ->
            val id = entry.arguments?.getString("id").orEmpty()
            PodcastDetailScreen(container = container, navController = navController, podcastId = id)
        }
    }
}
