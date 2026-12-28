<script setup lang="ts">
import PocketBase from 'pocketbase'

interface Entry {
  id: string
  day: string
  rating: number
  note: string
  tags: string[]
}

const pb = new PocketBase(import.meta.dev ? 'http://127.0.0.1:8090' : '/')
const user = ref(pb.authStore.record)
const email = ref('')
const password = ref('')
const error = ref('')
const busy = ref(false)
const entries = ref<Entry[]>([])
const tab = ref<'journal' | 'progress' | 'calendar'>('journal')
const localDay = (date: Date) => `${date.getFullYear()}-${String(date.getMonth() + 1).padStart(2, '0')}-${String(date.getDate()).padStart(2, '0')}`
const today = localDay(new Date())
const monthAgo = new Date()
monthAgo.setMonth(monthAgo.getMonth() - 1)
const from = ref(localDay(monthAgo))
const to = ref(today)
const calendarMonth = ref(today.slice(0, 7))
const day = ref(today)
const rating = ref(5)
const note = ref('')
const tags = ref<string[]>([])
const tagInput = ref('')
const editing = ref('')
const suggestions = computed(() => [...new Set(entries.value.flatMap(e => e.tags))].sort())

const message = (e: unknown) => e instanceof Error ? e.message : 'Something went wrong. Please try again.'
async function load() {
  try {
    entries.value = await pb.collection('entries').getFullList<Entry>({ sort: '-day' })
  } catch (e) {
    error.value = `Could not load entries: ${message(e)}`
  }
}
async function login() {
  error.value = ''
  busy.value = true
  try {
    await pb.collection('users').authWithPassword(email.value, password.value)
    user.value = pb.authStore.record
    password.value = ''
    await load()
  } catch (e) {
    error.value = `Sign in failed: ${message(e)}`
  } finally { busy.value = false }
}
function logout() {
  pb.authStore.clear()
  user.value = null
  entries.value = []
  reset()
}
function addTag() {
  const value = tagInput.value.trim()
  if (!value) return
  if (value.length > 60 || tags.value.length >= 50) {
    error.value = 'Use at most 50 tags, each no longer than 60 characters.'
    return
  }
  if (!tags.value.some(t => t.toLocaleLowerCase() === value.toLocaleLowerCase())) tags.value.push(value)
  tagInput.value = ''
}
function reset() {
  editing.value = ''
  day.value = today
  rating.value = 5
  note.value = ''
  tags.value = []
  tagInput.value = ''
}
async function save() {
  error.value = ''
  if (tagInput.value.trim()) addTag()
  if (error.value) return
  busy.value = true
  try {
    const data = { day: day.value, rating: rating.value, note: note.value, tags: tags.value }
    const existing = entries.value.find(entry => entry.day === day.value)
    if (editing.value) await pb.collection('entries').update(editing.value, data)
    else if (existing) await pb.collection('entries').update(existing.id, data)
    else await pb.collection('entries').create({ ...data, owner: user.value?.id })
    reset()
    await load()
  } catch (e) {
    error.value = `Could not save entry: ${message(e)}`
  } finally { busy.value = false }
}
function edit(entry: Entry) {
  editing.value = entry.id
  day.value = entry.day
  rating.value = entry.rating
  note.value = entry.note
  tags.value = [...entry.tags]
  tab.value = 'journal'
  window.scrollTo({ top: 0, behavior: 'smooth' })
}
async function remove(entry: Entry) {
  if (!confirm(`Delete the entry for ${entry.day}?`)) return
  try {
    await pb.collection('entries').delete(entry.id)
    if (editing.value === entry.id) reset()
    await load()
  } catch (e) { error.value = `Could not delete entry: ${message(e)}` }
}
const filtered = computed(() => entries.value.filter(e => e.day >= from.value && e.day <= to.value))
const chartDays = computed(() => {
  const groups = new Map<string, number[]>()
  for (const e of filtered.value) groups.set(e.day, [...(groups.get(e.day) || []), e.rating])
  return [...groups].sort(([a], [b]) => a.localeCompare(b)).map(([date, values]) => ({
    date, rating: values.reduce((a, b) => a + b, 0) / values.length
  }))
})
const chartPoints = computed(() => chartDays.value.map((d, i) => ({
  ...d, x: chartDays.value.length === 1 ? 300 : 40 + i * 520 / (chartDays.value.length - 1), y: 205 - (d.rating - 1) * 20
})))
const commonTags = computed(() => {
  const counts = new Map<string, { name: string, count: number }>()
  for (const e of filtered.value) for (const tag of e.tags) {
    const key = tag.toLocaleLowerCase()
    const item = counts.get(key) || { name: tag, count: 0 }
    item.count++
    counts.set(key, item)
  }
  return [...counts.values()].sort((a, b) => b.count - a.count || a.name.localeCompare(b.name)).slice(0, 10)
})
const calendarCells = computed(() => {
  const [year, month] = calendarMonth.value.split('-').map(Number)
  const first = new Date(year!, month! - 1, 1)
  const count = new Date(year!, month!, 0).getDate()
  const cells: { date: string, entries: Entry[] }[] = Array.from({ length: first.getDay() }, () => ({ date: '', entries: [] }))
  for (let n = 1; n <= count; n++) {
    const date = localDay(new Date(year!, month! - 1, n))
    cells.push({ date, entries: entries.value.filter(e => e.day === date) })
  }
  return cells
})
function moveMonth(offset: number) {
  const [y, m] = calendarMonth.value.split('-').map(Number)
  calendarMonth.value = localDay(new Date(y!, m! - 1 + offset, 1)).slice(0, 7)
}
onMounted(async () => {
  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.register('/sw.js').catch(e => console.error('Service worker registration failed:', e))
  }
  if (pb.authStore.isValid) {
    try {
      await pb.collection('users').authRefresh()
      user.value = pb.authStore.record
      await load()
    } catch (e) {
      pb.authStore.clear()
      user.value = null
      error.value = `Session expired or could not be refreshed: ${message(e)}`
    }
  } else {
    pb.authStore.clear()
    user.value = null
  }
})
</script>

<template>
  <div class="shell">
    <header><div><span class="flower">✿</span><strong>Daisy</strong><small> A little space for your wellbeing</small></div><button v-if="user" class="quiet" @click="logout">Sign out</button></header>
    <main>
      <p v-if="error" class="error" role="alert">{{ error }}</p>
      <section v-if="!user" class="card login">
        <h1>Welcome to Daisy</h1><p>Sign in to your private wellness journal.</p>
        <form @submit.prevent="login">
          <label>Email<input v-model="email" type="email" autocomplete="username" required></label>
          <label>Password<input v-model="password" type="password" autocomplete="current-password" required></label>
          <button :disabled="busy">Sign in</button>
        </form>
      </section>
      <template v-else>
        <nav aria-label="Main navigation">
          <button v-for="item in (['journal', 'progress', 'calendar'] as const)" :key="item" :class="{ active: tab === item }" @click="tab = item">{{ item }}</button>
        </nav>
        <section v-if="tab === 'journal'">
          <div class="intro"><h1>Your daily check-in</h1><p>Notice the little things. Your entries are private to your account.</p></div>
          <form class="card" @submit.prevent="save">
            <h2>{{ editing ? 'Edit entry' : 'How was your day?' }}</h2>
            <div class="row"><label>Date<input v-model="day" type="date" required></label><label>Rating <strong>{{ rating }} / 10</strong><input v-model.number="rating" type="range" min="1" max="10" step="1"></label></div>
            <label>Tags <span class="hint">Food, medicine, exercise, or anything else</span>
              <div class="tags"><span v-for="tag in tags" :key="tag" class="chip">{{ tag }} <button type="button" :aria-label="`Remove ${tag}`" @click="tags = tags.filter(t => t !== tag)">×</button></span></div>
              <div class="tag-input"><input v-model="tagInput" list="tag-suggestions" maxlength="60" placeholder="Add a tag" @keydown.enter.prevent="addTag"><button type="button" class="secondary" @click="addTag">Add</button></div>
              <datalist id="tag-suggestions"><option v-for="tag in suggestions" :key="tag" :value="tag" /></datalist>
            </label>
            <label>Notes <span class="hint">Optional</span><textarea v-model="note" maxlength="10000" rows="4" placeholder="Anything you'd like to remember?"></textarea></label>
            <div class="actions"><button :disabled="busy">{{ editing ? 'Save changes' : 'Save entry' }}</button><button v-if="editing" type="button" class="secondary" @click="reset">Cancel</button></div>
          </form>
          <h2>Recent entries</h2><p v-if="!entries.length">No entries yet. Start with a check-in above.</p>
          <article v-for="entry in entries" :key="entry.id" class="card entry">
            <div class="entry-head"><strong>{{ entry.day }}</strong><span class="score">{{ entry.rating }} / 10</span></div>
            <p v-if="entry.note" class="note">{{ entry.note }}</p>
            <div class="tags"><span v-for="tag in entry.tags" :key="tag" class="chip">{{ tag }}</span></div>
            <div class="actions"><button class="quiet" @click="edit(entry)">Edit</button><button class="quiet danger" @click="remove(entry)">Delete</button></div>
          </article>
        </section>
        <section v-else-if="tab === 'progress'">
          <div class="intro"><h1>Your progress</h1><p>Ratings are self-reported, not a medical assessment.</p></div>
          <div class="card">
            <div class="row"><label>From<input v-model="from" type="date"></label><label>To<input v-model="to" type="date"></label></div>
            <p v-if="from > to" class="error">The start date must be before the end date.</p>
            <template v-else>
              <h2>Daily rating</h2><p class="hint">Multiple entries on a day are averaged.</p>
              <p v-if="!chartPoints.length">No entries in this date range.</p>
              <template v-else>
                <svg class="chart" viewBox="0 0 600 235" role="img" aria-label="Daily average rating chart">
                  <line v-for="n in 10" :key="n" x1="40" x2="560" :y1="205 - (n - 1) * 20" :y2="205 - (n - 1) * 20" stroke="#e0e9e2" />
                  <text v-for="n in [1, 5, 10]" :key="n" x="8" :y="209 - (n - 1) * 20" font-size="12">{{ n }}</text>
                  <polyline :points="chartPoints.map(p => `${p.x},${p.y}`).join(' ')" fill="none" stroke="#426b58" stroke-width="3" />
                  <circle v-for="point in chartPoints" :key="point.date" :cx="point.x" :cy="point.y" r="5" fill="#426b58"><title>{{ point.date }}: {{ point.rating.toFixed(1) }}</title></circle>
                </svg>
                <div class="chart-labels"><span>{{ chartDays[0]?.date }}</span><span>{{ chartDays[chartDays.length - 1]?.date }}</span></div>
                <details><summary>View chart data</summary><ul><li v-for="item in chartDays" :key="item.date">{{ item.date }}: {{ item.rating.toFixed(1) }} / 10</li></ul></details>
              </template>
              <h2>Common tags</h2><p v-if="!commonTags.length">No tags in this date range.</p><div class="tags"><span v-for="tag in commonTags" :key="tag.name" class="chip">{{ tag.name }} · {{ tag.count }}</span></div>
            </template>
          </div>
        </section>
        <section v-else>
          <div class="intro"><h1>Calendar</h1><p>Your days at a glance.</p></div>
          <div class="card">
            <div class="calendar-controls"><button class="secondary" aria-label="Previous month" @click="moveMonth(-1)">←</button><label>Month<input v-model="calendarMonth" type="month"></label><button class="secondary" aria-label="Next month" @click="moveMonth(1)">→</button></div>
            <div class="calendar">
              <strong v-for="weekday in ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']" :key="weekday">{{ weekday }}</strong>
              <div v-for="(cell, index) in calendarCells" :key="index" class="cell">
                <template v-if="cell.date"><b>{{ Number(cell.date.slice(-2)) }}</b><div v-for="entry in cell.entries" :key="entry.id" class="calendar-entry"><strong>{{ entry.rating }}/10</strong><span>{{ entry.tags.join(', ') }}</span><span>{{ entry.note }}</span><button class="quiet" @click="edit(entry)">View / edit</button></div></template>
              </div>
            </div>
          </div>
        </section>
      </template>
    </main>
  </div>
</template>
