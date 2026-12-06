# Documents

Manuscripts and analysis notebooks are documents, opened, saved and recovered
by macOS. Research Library is a single app-wide window over the shared bibliography
store; it does not create or open document snapshots.

| Kind | File | Holds |
| :-- | :-- | :-- |
| Manuscript | `Name.wrtx` | The text and its active bibliography identity |
| Analysis notebook | `Name.wrstatx` | Steps, missing-value codes, and every CSV they read |

## Research Library

**File → Research Library** or **Open Research Library** on the welcome screen
opens the same persistent catalog every time. **Import .bib Files** copies files
chosen in Finder into WriterTex's sandboxed Library/Application Support/WriterTex
container. Comments, macros and original encodings are preserved. Importing the
same bibliography again reuses the existing library when its name and contents
match. A changed file remains separate, so it cannot overwrite existing research.

Double-click a reference to edit its fields; search Crossref to add papers to the
selected bibliography. Edits immediately reach every manuscript using that library
and are saved to the app's container. **Export Selected .bib** remains available
for other applications.

Standalone `.bibworkspace` documents are deprecated. They no longer appear in
New, Open, recent documents, or the welcome screen, and there is no workspace
snapshot export action. Existing external files are left on disk. The internal
`Library.bibworkspace` storage format remains in place for compatibility.

On the first launch of the updated app, exact snapshot copies within a filename
family are consolidated. Distinct contents are kept. Saved manuscript identities
and Safari destination preferences continue to resolve to the surviving library.
This is a one-time repair; intentionally creating new empty bibliographies later
still creates separate libraries.

## Provenance and Spotlight

Each save stamps the file with who made it, everyone who has saved it, who
saved it last, when, and which WriterTex version did. The name is the one used
for comments: the Author Name in Settings, else the Mac account's full name. A
`.wrtx` keeps this beside its text; a `.wrstatx` keeps it in `notebook.json`.
Files saved before provenance have none until they are saved again.

The WriterTexSpotlight importer reads it from the file, never from the indexing
Mac's settings, so a file someone sent stays credited to them. It indexes the
author, contributors, last editor and dates, plus a manuscript's text or a
notebook's dataset names.

## Manuscripts and their bibliography

A `.wrtx` stores its native rich text, styles, and the identity of its active
bibliography. In References, choose **Choose from Research Library**. The chooser
searches existing library names and can import `.bib` files from anywhere Finder
allows. Importing adds a managed copy; **Use Bibliography** selects it for the
manuscript. No intermediate export is needed.

Multiple manuscripts can use the same bibliography. Crossref additions, reference
edits, and Safari captures appear in all of them. Choosing a library and editing
its references support Undo. Undo refuses to overwrite a bibliography changed
subsequently in another window. Older manuscripts with external security-scoped
`.bib` links continue to work; choosing a managed library replaces that link.
On another Mac, import the exported `.bib` into Research Library and choose it
again in the manuscript.

## Safari captures

Choose a destination in the **CiteTex menu bar menu**, or select a bibliography in
a research window and choose **Send Safari Captures Here**. Managed destinations
stay available even when all manuscript and Research Library windows are closed.
The selected managed destination is remembered across app launches. WriterTex
must be running to drain the Safari extension's inbox; otherwise captures wait
there until it opens. A capture is removed from that inbox only after the shared
library has been written successfully. Failed writes leave captures pending.

## Notebooks and their datasets

A `.wrstatx` is a package, a folder Finder shows as one file:

```
Name.wrstatx/
  notebook.json      steps, missing-value codes and provenance
  Datasets/
    survey.csv       each table the steps read
```

Importing a CSV copies it in, giving a taken name a number rather than
replacing a table, so the notebook opens the same wherever it is sent. A
notebook holds up to 64 datasets of up to 32 MB each. Steps name their table by
file name inside `Datasets`. Removing a dataset keeps the steps that read it;
they report it missing when run. Rows and columns are added and deleted from
the dataset's edit menu at the selected cell, and columns are renamed, added and
deleted in the inspector. Steps follow a column that moves or is renamed; a step
reading a deleted column reports it missing rather than reading its neighbour.
Each column's variable type is read from its cells, skipping blanks and missing
codes: only 0/1, yes/no or true/false (any case) is logical; whole numbers are
integer and other numbers numeric; ISO 8601 values are a date, time or
date-time; text repeating at most 50 levels, each used about twice, is a factor;
anything else, or a column with no values, is character. Read types follow the
cells and missing codes and are not saved. A type chosen in a column's popover
overrides the read one and is saved with the notebook; Automatic goes back to it.
Compute Variable writes an Excel-style formula's value for every case into a
new or existing column: `+ - * / ^`, comparisons (1 or 0), `&` to join text,
`"text"`, bare one-word headers or `[Any Header]`, and ABS, SQRT, EXP, LN, LOG10,
INT, ROUND, SUM, MEAN/AVERAGE, MIN, MAX, IF, AND, OR, NOT and ISBLANK. Missing
follows SPSS: arithmetic on a blank or missing code is blank, while SUM, MEAN,
MIN and MAX skip it. Recode Variable maps values, numeric ranges (open at either
end), missing values and everything else to a new value, a blank or the old
value, first rule first, into the same variable or a new one. Both preview the
first rows, write into the CSV, and undo in one step.
A step's sheet lists the variables on the left and the step's roles on the
right (Outcome, Factor, Predictors, Variables…), each taking one variable or a
list. A click adds a variable to the highlighted role, which then moves on once
full; clicking a picked variable takes it out. Variables can be dragged into any
role, reordered within a list role, moved between roles (into a full role,
they trade places), or dragged back to the list to take them out. A variable
fills one role at most, and a list role's order
is the order the step reads and reports them in.
Two-Way ANOVA crosses two factors: every cell's N, mean and SD, both main
effects and their interaction with Type III sums of squares (sum-to-zero coding,
as SPSS reports; R's `drop1`, not `anova()`), partial η², and Levene's test
across the cells. Every combination of levels needs at least one case. The
step is stored as a factorial ANOVA over a list of factors, so more factors need
only a wider role.
Every change to steps, codes or datasets is undoable. Results are recomputed and never saved; Export Results writes them to
a new `.wrtx` manuscript, with each step as a heading and each result table as a
native table, and opens it in its own window, or as a Markdown report. Each
step's Copy button puts its result on the pasteboard to paste into a manuscript
as a native table, into another app as RTF, or into a spreadsheet as tab-separated rows. Export R
Script writes the steps as R that reads the datasets inside the saved package.

## Sandbox

The App Sandbox grants WriterTex only the files the user picks. Documents
themselves are handled by the system. A linked `.bib` is written in place,
because the sandbox grants the file but not its folder, where an atomic save
would need to put its temporary copy. Exports ask for their destination.
