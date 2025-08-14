import { Controller } from "@hotwired/stimulus";
export default class extends Controller {
  connect(){ this.on = this.onScroll.bind(this); addEventListener("scroll", this.on); this.on(); }
  disconnect(){ removeEventListener("scroll", this.on); }
  onScroll(){ this.element.classList.toggle("is-stuck", scrollY > 16) }
}
