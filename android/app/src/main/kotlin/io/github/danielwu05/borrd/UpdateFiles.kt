package io.github.danielwu05.borrd

import androidx.core.content.FileProvider

// A class of its own, because plugins may bring a FileProvider too.
class UpdateFiles : FileProvider()
