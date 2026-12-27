// Vector artwork for the Clipy cat, one SVG group per pose (viewBox 0 0 1435 1015).
// Taken verbatim from the "Clipy glass redesign" canvas; drawn by CatRenderer.

enum CatArtwork {
    static let markup: [CatPose: String] = [
        .stretch: #"""
        <g>
        <ellipse cx="840" cy="738" rx="450" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#fur)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="far">
        <path d="M690 560 C620 610 556 656 494 700" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M690 560 C620 610 556 656 494 700" fill="none" stroke="var(--c-low)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M470 694 C464 700 464 709 469 715 M493 706 C487 712 487 721 492 727" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g data-n="body">
        <path d="M730 480 C690 570 640 628 588 672 C548 684 544 742 588 748 C616 752 640 746 664 734 C736 700 812 694 890 672 C966 650 1030 612 1062 568 C1096 606 1112 652 1098 692 C1062 700 1064 744 1106 748 H1178 C1210 748 1226 726 1218 692 C1208 654 1202 612 1210 560 C1226 478 1216 384 1156 330 C1084 268 956 300 876 368 C820 416 762 420 730 480 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M902 372 C972 312 1072 296 1132 342" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1062 568 C1036 532 1036 486 1062 448" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1112 714 C1105 720 1105 729 1110 736 M1142 716 C1135 722 1135 731 1140 738 M578 706 C571 712 571 721 576 728 M606 712 C599 718 599 727 604 734" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g transform="translate(-26 -96) rotate(9 680 510)">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M538 574 C545 540 588 534 604 562 M710 546 C718 510 768 502 786 530" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="yawn">
        <path d="M668 596 C692 592 704 606 703 628 C701 652 688 662 674 662 C656 662 642 652 640 632 C638 610 648 599 668 596 Z" fill="var(--c-mouth)" stroke="var(--c-line)" stroke-width="9" stroke-linejoin="round"/>
        <path d="M649 645 C656 630 688 626 697 640 C691 652 684 656 674 656 C662 656 654 652 649 645 Z" fill="var(--c-tongue)"/></g>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <g transform="translate(236 290)">
        <circle r="46" fill="var(--c-gold)"/>
        <g data-n="rays" stroke="var(--c-gold)" stroke-width="12" stroke-linecap="round">
        <path d="M0 -68 V-90" transform="rotate(0)"/>
        <path d="M0 -68 V-90" transform="rotate(45)"/>
        <path d="M0 -68 V-90" transform="rotate(90)"/>
        <path d="M0 -68 V-90" transform="rotate(135)"/>
        <path d="M0 -68 V-90" transform="rotate(180)"/>
        <path d="M0 -68 V-90" transform="rotate(225)"/>
        <path d="M0 -68 V-90" transform="rotate(270)"/>
        <path d="M0 -68 V-90" transform="rotate(315)"/></g></g></g>
        """#,
        .play: #"""
        <g>
        <ellipse cx="890" cy="738" rx="290" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#fur)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="body">
        <path d="M724 330 C684 392 672 456 690 512 C706 560 734 590 740 640 C744 676 742 706 746 734 H1040 C1096 726 1114 662 1098 592 C1078 500 1016 424 956 352 C900 306 768 300 724 330 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M986 424 C1032 474 1064 534 1076 594" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1022 520 C946 508 892 572 902 642 C905 664 914 680 928 690" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1012 540 C958 540 918 584 921 634" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".45"/></g>
        <path d="M960 688 C900 670 868 700 872 724 C875 744 896 750 924 750 H1046 C1080 746 1096 722 1096 684" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M906 710 C898 716 898 725 903 732 M934 712 C927 718 927 727 932 734" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M738 640 C744 672 738 690 732 698 C704 708 698 748 738 752 H800 C838 752 846 722 834 698 C830 654 842 606 862 566 Z" fill="url(#fur)"/>
        <path d="M740 640 C744 672 738 690 732 698 C704 708 698 748 738 752 H800 C838 752 846 722 834 698 C830 654 842 606 862 566" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M752 720 C745 726 745 735 750 741 M784 722 C777 728 777 737 782 743" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="wave">
        <path d="M742 412 C688 424 632 398 598 352 C578 310 520 304 494 338 C468 374 484 416 522 430 C566 494 640 546 742 552 L790 500 L780 420 Z" fill="url(#fur)"/>
        <path d="M742 412 C688 424 632 398 598 352 C578 310 520 304 494 338 C468 374 484 416 522 430 C566 494 640 546 742 552" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <g fill="var(--c-ear)">
        <ellipse cx="535" cy="380" rx="20" ry="16" transform="rotate(38 535 380)"/>
        <circle cx="508" cy="372" r="8.5"/>
        <circle cx="516" cy="350" r="8.5"/>
        <circle cx="538" cy="341" r="8.5"/>
        <circle cx="559" cy="350" r="8.5"/></g></g>
        <g transform="translate(80 -262) rotate(12 680 510)">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <g data-n="blink" data-y="558">
        <ellipse cx="573" cy="558" rx="27" ry="32" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8"/>
        <ellipse cx="573" cy="558" rx="17" ry="23" fill="var(--c-pupil)"/>
        <circle cx="582" cy="546" r="9.5" fill="#fff"/>
        <circle cx="564" cy="571" r="4.5" fill="#fff" opacity=".85"/></g>
        <g data-n="blink" data-y="527">
        <ellipse cx="750" cy="527" rx="27" ry="32" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8"/>
        <ellipse cx="750" cy="527" rx="17" ry="23" fill="var(--c-pupil)"/>
        <circle cx="759" cy="515" r="9.5" fill="#fff"/>
        <circle cx="741" cy="540" r="4.5" fill="#fff" opacity=".85"/></g>
        <path d="M640 616 C642 652 702 646 706 604 C694 617 680 614 672 602 C664 620 652 622 640 616 Z" fill="var(--c-mouth)" stroke="var(--c-line)" stroke-width="8" stroke-linejoin="round"/>
        <path d="M655 636 C664 624 690 620 698 628 C692 644 664 650 655 636 Z" fill="var(--c-tongue)"/>
        <path d="M629 606 C638 628 668 626 672 598 C682 621 712 616 717 590" fill="none" stroke="var(--c-line)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <g transform="translate(400 240) scale(1.1)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g>
        <g transform="translate(466 140) scale(0.7)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g></g>
        """#,
        .wash: #"""
        <g>
        <ellipse cx="890" cy="738" rx="290" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#tail)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="body">
        <path d="M724 330 C684 392 672 456 690 512 C706 560 734 590 740 640 C744 676 742 706 746 734 H1040 C1096 726 1114 662 1098 592 C1078 500 1016 424 956 352 C900 306 768 300 724 330 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M986 424 C1032 474 1064 534 1076 594" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1022 520 C946 508 892 572 902 642 C905 664 914 680 928 690" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1012 540 C958 540 918 584 921 634" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".45"/></g>
        <path d="M960 688 C900 670 868 700 872 724 C875 744 896 750 924 750 H1046 C1080 746 1096 722 1096 684" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M906 710 C898 716 898 725 903 732 M934 712 C927 718 927 727 932 734" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M738 640 C744 672 738 690 732 698 C704 708 698 748 738 752 H800 C838 752 846 722 834 698 C830 654 842 606 862 566 Z" fill="url(#fur)"/>
        <path d="M740 640 C744 672 738 690 732 698 C704 708 698 748 738 752 H800 C838 752 846 722 834 698 C830 654 842 606 862 566" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M752 720 C745 726 745 735 750 741 M784 722 C777 728 777 737 782 743" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g transform="translate(80 -262) rotate(12 680 510)">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M540 566 C552 590 594 590 607 558 M712 537 C733 560 775 552 787 514" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="tongue">
        <path d="M656 612 C658 640 662 650 675 649 C689 647 692 636 691 607 Z" fill="var(--c-tongue)" stroke="var(--c-line)" stroke-width="7" stroke-linejoin="round"/>
        <path d="M674 616 L676 634" stroke="var(--c-line)" stroke-width="4" stroke-opacity=".5" stroke-linecap="round"/></g>
        <path d="M629 606 C638 628 668 626 672 598 C682 621 712 616 717 590" fill="none" stroke="var(--c-line)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <g data-n="wash">
        <path d="M704 566 C640 558 600 510 618 458 C634 414 690 390 742 398 C782 405 792 438 768 458 C752 472 728 478 716 494 L760 540 Z" fill="url(#fur)"/>
        <path d="M704 566 C640 558 600 510 618 458 C634 414 690 390 742 398 C782 405 792 438 768 458 C752 472 728 478 716 494" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M764 414 C772 419 774 428 771 436 M744 407 C752 412 754 420 751 428" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g transform="translate(1130 250) scale(1.1)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g>
        <g transform="translate(1082 372) scale(0.7)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g></g>
        """#,
        .loaf: #"""
        <g>
        <ellipse cx="820" cy="738" rx="430" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#tail)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="body">
        <path d="M690 735 C680 560 750 445 850 420 C900 391 958 382 1010 386 C1110 397 1172 468 1192 560 C1208 640 1186 718 1108 727 H930 C860 740 800 737 690 735 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M892 418 C930 402 975 397 1010 402 C1062 408 1108 436 1138 476" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1050 508 C982 512 950 560 957 610 C962 640 975 656 996 666" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1040 527 C1000 532 974 566 975 604" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".45"/></g>
        <path d="M1000 667 C950 650 912 674 915 700 C918 722 935 728 960 728 H1080" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M941 688 C932 694 931 704 935 711" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="chest">
        <path d="M505 700 C488 640 500 560 560 520 H880 L896 722 H545 C520 735 510 722 505 700 Z" fill="url(#fur)"/>
        <path d="M508 700 C488 640 500 560 560 520" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <path d="M860 610 C800 645 700 650 670 690 C655 716 680 743 722 744 C792 746 872 735 916 690" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M700 703 C691 709 690 719 694 727 M727 706 C719 712 718 721 722 729" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M498 690 C498 650 542 640 590 646 C642 654 668 692 644 726 C610 742 560 742 522 728 C506 721 498 706 498 690 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M612 706 C619 711 621 718 618 726 M634 696 C642 702 645 710 642 718" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g transform="translate(0 -76) rotate(10 680 510)">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <g transform="rotate(-9 573 556)">
        <g data-n="lid" data-y="556">
        <path d="M544 556 H602 C601 586 585 594 573 594 C561 594 545 586 544 556 Z" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8" stroke-linejoin="round"/>
        <path d="M557 556 H589 C588 578 580 584 573 584 C566 584 558 578 557 556 Z" fill="var(--c-pupil)"/>
        <circle cx="582" cy="566" r="6" fill="#fff"/></g>
        <path d="M537 556 H609" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g transform="rotate(-9 750 527)">
        <g data-n="lid" data-y="527">
        <path d="M721 527 H779 C778 557 762 565 750 565 C738 565 722 557 721 527 Z" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8" stroke-linejoin="round"/>
        <path d="M734 527 H766 C765 549 757 555 750 555 C743 555 735 549 734 527 Z" fill="var(--c-pupil)"/>
        <circle cx="759" cy="537" r="6" fill="#fff"/></g>
        <path d="M714 527 H786" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <path d="M629 606 C638 628 668 626 672 598 C682 621 712 616 717 590" fill="none" stroke="var(--c-line)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <g data-n="float" data-x="1190" data-y="250" transform="translate(1190 250)">
        <path d="M-60 0 A60 60 0 0 1 60 0 Z" fill="url(#set)"/>
        <g stroke="var(--c-dusk)" stroke-width="10" stroke-linecap="round">
        <path d="M-88 20 H88"/>
        <path d="M-58 44 H58"/>
        <path d="M-28 68 H28"/></g></g></g>
        """#,
        .drowsy: #"""
        <g>
        <ellipse cx="820" cy="738" rx="430" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#tail)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="body">
        <path d="M690 735 C680 560 750 445 850 420 C900 391 958 382 1010 386 C1110 397 1172 468 1192 560 C1208 640 1186 718 1108 727 H930 C860 740 800 737 690 735 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M892 418 C930 402 975 397 1010 402 C1062 408 1108 436 1138 476" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1050 508 C982 512 950 560 957 610 C962 640 975 656 996 666" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1040 527 C1000 532 974 566 975 604" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".45"/></g>
        <path d="M1000 667 C950 650 912 674 915 700 C918 722 935 728 960 728 H1080" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M941 688 C932 694 931 704 935 711" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="chest">
        <path d="M505 700 C488 640 500 560 560 520 H880 L896 722 H545 C520 735 510 722 505 700 Z" fill="url(#fur)"/>
        <path d="M508 700 C488 640 500 560 560 520" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <path d="M860 610 C800 645 700 650 670 690 C655 716 680 743 722 744 C792 746 872 735 916 690" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M700 703 C691 709 690 719 694 727 M727 706 C719 712 718 721 722 729" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M498 690 C498 650 542 640 590 646 C642 654 668 692 644 726 C610 742 560 742 522 728 C506 721 498 706 498 690 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M612 706 C619 711 621 718 618 726 M634 696 C642 702 645 710 642 718" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g transform="">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <g transform="rotate(-22 573 560)">
        <g data-n="lid" data-y="560">
        <path d="M544 560 H602 C601 590 585 598 573 598 C561 598 545 590 544 560 Z" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8" stroke-linejoin="round"/>
        <path d="M557 560 H589 C588 582 580 588 573 588 C566 588 558 582 557 560 Z" fill="var(--c-pupil)"/>
        <circle cx="582" cy="570" r="6" fill="#fff"/></g>
        <path d="M537 560 H609" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g transform="rotate(3 752 532)">
        <g data-n="lid" data-y="532">
        <path d="M723 532 H781 C780 562 764 570 752 570 C740 570 724 562 723 532 Z" fill="var(--c-eye)" stroke="var(--c-line)" stroke-width="8" stroke-linejoin="round"/>
        <path d="M736 532 H768 C767 554 759 560 752 560 C745 560 737 554 736 532 Z" fill="var(--c-pupil)"/>
        <circle cx="761" cy="542" r="6" fill="#fff"/></g>
        <path d="M716 532 H788" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/></g>
        <g data-n="yawn">
        <path d="M668 596 C692 592 704 606 703 628 C701 652 688 662 674 662 C656 662 642 652 640 632 C638 610 648 599 668 596 Z" fill="var(--c-mouth)" stroke="var(--c-line)" stroke-width="9" stroke-linejoin="round"/>
        <path d="M649 645 C656 630 688 626 697 640 C691 652 684 656 674 656 C662 656 654 652 649 645 Z" fill="var(--c-tongue)"/></g>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <path data-n="z" data-of="1" d="M-34 -38 H34 L-34 38 H34" transform="translate(300 420) scale(0.75)" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/></g>
        """#,
        .sleep: #"""
        <g>
        <ellipse cx="820" cy="738" rx="430" ry="44" fill="url(#shade)"/>
        <path data-n="tail" d="M1100 600 L1150 760" transform="translate(10 14)" fill="none" stroke="#26315E" stroke-opacity=".13" stroke-width="108" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="var(--c-line)" stroke-width="100" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="tail" d="M1100 600 L1150 760" fill="none" stroke="url(#tail)" stroke-width="74" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="body">
        <path d="M690 735 C680 560 750 445 850 420 C900 391 958 382 1010 386 C1110 397 1172 468 1192 560 C1208 640 1186 718 1108 727 H930 C860 740 800 737 690 735 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M892 418 C930 402 975 397 1010 402 C1062 408 1108 436 1138 476" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M1050 508 C982 512 950 560 957 610 C962 640 975 656 996 666" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M1040 527 C1000 532 974 566 975 604" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".45"/></g>
        <path d="M1000 667 C950 650 912 674 915 700 C918 722 935 728 960 728 H1080" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M941 688 C932 694 931 704 935 711" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M860 610 C800 645 700 650 670 690 C655 716 680 743 722 744 C792 746 872 735 916 690" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M700 703 C691 709 690 719 694 727 M727 706 C719 712 718 721 722 729" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M495 640 C489 690 498 714 520 725 C560 742 610 742 640 728 C662 712 652 660 610 640 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M612 706 C619 711 621 718 618 726 M634 696 C642 702 645 710 642 718" fill="none" stroke="var(--c-line)" stroke-width="8" stroke-linecap="round" stroke-linejoin="round"/>
        <g transform="">
        <g data-n="head">
        <path d="M470 500 C445 450 430 392 431 360 C432 341 448 341 470 343 C510 348 545 364 566 382 C610 353 660 346 704 353 C726 318 760 282 793 269 C813 263 825 285 832 310 C845 350 852 390 850 424 C880 460 890 510 880 550 C864 620 780 656 690 666 C600 673 510 652 483 602 C465 570 463 530 470 500 Z" fill="url(#fur)" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M449 362 C482 368 512 386 532 408 L508 422 L512 432 L498 446 L501 458 L487 486 C465 450 449 402 449 362 Z M802 288 C822 322 837 372 836 418 L822 398 L816 402 L800 380 L793 386 L780 372 L757 370 C766 336 782 307 802 288 Z" fill="var(--c-ear)"/>
        <path d="M588 389 C622 370 662 364 700 369" fill="none" stroke="var(--c-hi)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round" stroke-opacity=".7"/>
        <path d="M540 566 C552 590 594 590 607 558 M712 537 C733 560 775 552 787 514" fill="none" stroke="var(--c-line)" stroke-width="13" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M629 606 C638 628 668 626 672 598 C682 621 712 616 717 590" fill="none" stroke="var(--c-line)" stroke-width="9" stroke-linecap="round" stroke-linejoin="round"/>
        <path d="M646 575 C654 567 675 564 685 568 C685 580 676 592 668 594 C658 592 648 585 646 575 Z" fill="var(--c-nose)"/>
        <path d="M502 588 L420 606 M507 618 L445 652 M836 528 C862 515 900 512 930 518 M836 558 C870 556 900 565 920 575" fill="none" stroke="var(--c-line)" stroke-width="7" stroke-linecap="round" stroke-linejoin="round"/></g></g>
        <path data-n="z" data-of="3" d="M-34 -38 H34 L-34 38 H34" transform="translate(300 420) scale(0.75)" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="z" data-of="3" d="M-34 -38 H34 L-34 38 H34" transform="translate(255 306) scale(1)" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/>
        <path data-n="z" data-of="3" d="M-34 -38 H34 L-34 38 H34" transform="translate(352 156) scale(1.2)" fill="none" stroke="#fff" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/>
        <g data-n="float" data-x="1180" data-y="240" transform="translate(1180 240)">
        <path d="M-8 -66 C52 -52 72 14 32 56 C0 88 -52 84 -76 50 C-30 58 10 30 14 -10 C16 -32 8 -52 -8 -66 Z" fill="var(--c-gold)"/></g>
        <g transform="translate(1050 180) scale(0.55)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g>
        <g transform="translate(1270 370) scale(0.62)">
        <path data-n="star" d="M0 -40 C5 -10 10 -5 34 0 C10 5 5 10 0 40 C-5 10 -10 5 -34 0 C-10 -5 -5 -10 0 -40 Z" fill="var(--c-gold)"/></g></g>
        """#,
    ]
}
