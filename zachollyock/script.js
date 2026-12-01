// Make every set of tabs on the page work on its own
document.querySelectorAll(".tab-button").forEach(function (button) {
    button.addEventListener("click", function () {

        // find the set of tabs this button belongs to
        const tabs = button.closest(".tabs");

        // clear "active" inside THIS set only
        tabs.querySelectorAll(".tab-button").forEach(function (b) {
            b.classList.remove("active");
        });
        tabs.querySelectorAll(".tab-panel").forEach(function (p) {
            p.classList.remove("active");
        });

        // turn on the clicked button and its matching image
        button.classList.add("active");
        tabs.querySelector("#" + button.dataset.tab).classList.add("active");
    });
});