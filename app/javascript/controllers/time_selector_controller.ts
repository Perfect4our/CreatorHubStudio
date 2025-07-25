// @ts-nocheck
/* eslint-disable import/no-unresolved */
/* Declare missing modules for TS */
declare module "@hotwired/stimulus";
declare module "@hotwired/turbo-rails";
import { Controller } from "@hotwired/stimulus";
import { Turbo } from "@hotwired/turbo-rails";

// Connects to data-controller="time-selector"
export default class TimeSelectorController extends Controller<any> {
  static targets = ["button", "dropdown", "selected"];
  declare buttonTarget: HTMLElement;
  declare dropdownTarget: HTMLElement;
  declare selectedTarget: HTMLElement;
  private outsideClickHandler!: (event: Event) => void;

  connect(): void {
    // Close dropdown when clicking outside
    this.outsideClickHandler = this.handleOutsideClick.bind(this);
    document.addEventListener("click", this.outsideClickHandler);
  }

  disconnect(): void {
    document.removeEventListener("click", this.outsideClickHandler);
  }

  // Toggle dropdown open/close
  toggleDropdown(event: Event): void {
    event.preventDefault();
    event.stopPropagation();
    if (this.dropdownTarget.classList.contains("hidden")) {
      this.openDropdown();
    } else {
      this.closeDropdown();
    }
  }

  openDropdown(): void {
    this.dropdownTarget.classList.remove("hidden", "opacity-0");
    this.dropdownTarget.classList.add("opacity-100", "transition", "ease-out", "duration-200");
    this.buttonTarget.setAttribute("aria-expanded", "true");
  }

  closeDropdown(): void {
    this.dropdownTarget.classList.add("opacity-0", "transition", "ease-in", "duration-150");
    this.dropdownTarget.classList.remove("opacity-100");
    this.buttonTarget.setAttribute("aria-expanded", "false");
    // Wait for animation then hide
    setTimeout(() => {
      this.dropdownTarget.classList.add("hidden");
    }, 150);
  }

  // Handle selection of a time period
  selectPeriod(event: Event): void {
    event.preventDefault();
    event.stopPropagation();
    const el = event.currentTarget as HTMLElement;
    const period = el.dataset.period;
    const label = el.textContent?.trim();
    if (label) {
      this.selectedTarget.textContent = label;
    }
    this.closeDropdown();
    if (period) {
      // Update URL and navigate
      const url = new URL(window.location.href);
      url.searchParams.set("range", period);
      Turbo.visit(url.toString(), { frame: "dashboard_stats" });
    }
  }

  private handleOutsideClick(event: Event): void {
    if (!this.element.contains(event.target as Node)) {
      if (!this.dropdownTarget.classList.contains("hidden")) {
        this.closeDropdown();
      }
    }
  }
} 