///|
priv struct Cost {
  first : Int64
  second : Int64
}

///|
let zero_cost : Cost = { first: 0L, second: 0L, }

///|
fn Cost::plus(self : Cost, other : Cost) -> Cost {
  { first: self.first + other.first, second: self.second + other.second, }
}

///|
fn Cost::minus(self : Cost, other : Cost) -> Cost {
  { first: self.first - other.first, second: self.second - other.second, }
}

///|
fn Cost::before(self : Cost, other : Cost) -> Bool {
  self.first < other.first ||
  (self.first == other.first && self.second < other.second)
}

///|
fn Cost::same(self : Cost, other : Cost) -> Bool {
  self.first == other.first && self.second == other.second
}

///|
priv struct Link {
  to : Int32
  reverse : Int32
  mut capacity : Int32
  cost : Cost
}

///|
priv struct Network {
  edges : Array[Array[Link]]
}

///|
fn Network::new(count : Int32) -> Network {
  { edges: Array::makei(count, _ => []), }
}

///|
fn Network::connect(
  self : Network,
  from : Int32,
  to : Int32,
  capacity : Int32,
  cost : Cost,
) -> Int32 {
  let forward = self.edges[from].length()
  let reverse = self.edges[to].length()
  self.edges[from].push({ to, reverse, capacity, cost, })
  self.edges[to].push({
    to: from,
    reverse: forward,
    capacity: 0,
    cost: zero_cost.minus(cost),
  })
  forward
}

///|
/// Shortest distances from an implicit zero-cost source into all vertices.
/// Before any augmentation the positive-capacity graph is acyclic.
fn Network::labels(self : Network) -> Array[Cost] {
  let count = self.edges.length()
  let potential = Array::make(count, zero_cost)
  for _ in 0..<count {
    let mut changed = false
    for from, edges in self.edges {
      for edge in edges {
        if edge.capacity > 0 {
          let next = potential[from].plus(edge.cost)
          if next.before(potential[edge.to]) {
            potential[edge.to] = next
            changed = true
          }
        }
      }
    }
    if !changed {
      break
    }
  }
  potential
}

///|
priv struct Visit {
  index : Int32
  distance : Cost
}

///|
fn visit_before(a : Visit, b : Visit) -> Bool {
  a.distance.before(b.distance) ||
  (a.distance.same(b.distance) && a.index < b.index)
}

///|
fn enqueue(heap : Array[Visit], item : Visit) -> Unit {
  let mut index = heap.length()
  heap.push(item)
  while index > 0 {
    let parent = (index - 1) / 2
    if !visit_before(item, heap[parent]) {
      break
    }
    heap[index] = heap[parent]
    index = parent
  }
  heap[index] = item
}

///|
fn dequeue(heap : Array[Visit]) -> Visit {
  let first = heap[0]
  let tail = heap.pop().unwrap()
  if !heap.is_empty() {
    let mut i = 0
    while i * 2 + 1 < heap.length() {
      let left = i * 2 + 1
      let right = left + 1
      let child = if right < heap.length() &&
        visit_before(heap[right], heap[left]) {
        right
      } else {
        left
      }
      if !visit_before(heap[child], tail) {
        break
      }
      heap[i] = heap[child]
      i = child
    }
    heap[i] = tail
  }
  first
}

///|
priv struct Paths {
  distance : Array[Cost?]
  parent_vertex : Array[Int32]
  parent_edge : Array[Int32]
}

///|
fn Network::shortest(
  self : Network,
  source : Int32,
  potential : Array[Cost],
) -> Paths {
  let n = self.edges.length()
  let distance : Array[Cost?] = Array::make(n, None)
  let parent_vertex = Array::make(n, -1)
  let parent_edge = Array::make(n, -1)
  let heap : Array[Visit] = []
  distance[source] = Some(zero_cost)
  enqueue(heap, { index: source, distance: zero_cost, })
  while !heap.is_empty() {
    let current = dequeue(heap)
    let u = current.index
    if distance[u] is Some(best) && current.distance.same(best) {
      for index, link in self.edges[u] {
        if link.capacity == 0 {
          continue
        }
        let reduced = link.cost.plus(potential[u]).minus(potential[link.to])
        let next = best.plus(reduced)
        if distance[link.to] is Some(previous) && !next.before(previous) {
          continue
        }
        distance[link.to] = Some(next)
        parent_vertex[link.to] = u
        parent_edge[link.to] = index
        enqueue(heap, { index: link.to, distance: next, })
      }
    }
  }
  { distance, parent_vertex, parent_edge, }
}

///|
fn Network::reachable(self : Network, source : Int32) -> Array[Bool] {
  let visited = Array::make(self.edges.length(), false)
  let queue = [source]
  visited[source] = true
  for i = 0; i < queue.length(); i = i + 1 {
    for link in self.edges[queue[i]] {
      if link.capacity > 0 && !visited[link.to] {
        visited[link.to] = true
        queue.push(link.to)
      }
    }
  }
  visited
}

///|
fn Network::send(
  self : Network,
  source : Int32,
  sink : Int32,
  required : Int32,
) -> Int32 {
  let potential = self.labels()
  let mut sent = 0
  while sent < required {
    let paths = self.shortest(source, potential)
    if paths.distance[sink] is None {
      break
    }
    // New reverse edges only connect vertices reached by this search.
    // Unreachable vertices can keep their previous labels in the next search.
    for i, distance in paths.distance {
      if distance is Some(d) {
        potential[i] = potential[i].plus(d)
      }
    }
    let mut amount = required - sent
    let mut v = sink
    while v != source {
      let u = paths.parent_vertex[v]
      let available = self.edges[u][paths.parent_edge[v]].capacity
      if available < amount {
        amount = available
      }
      v = u
    }
    v = sink
    while v != source {
      let u = paths.parent_vertex[v]
      let edge = self.edges[u][paths.parent_edge[v]]
      edge.capacity = edge.capacity - amount
      let back = self.edges[v][edge.reverse]
      back.capacity = back.capacity + amount
      v = u
    }
    sent = sent + amount
  }
  sent
}
