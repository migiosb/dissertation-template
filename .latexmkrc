# Verwende XeLaTeX für die Hauptdatei Diss.tex

#$pdf_mode = 5. Nutzt xelatex zur direkten PDF-Erstellung (über xdvipdfmx).
$pdf_mode = 5;
$xelatex = 'xelatex -synctex=-1 -halt-on-error -interaction=nonstopmode -file-line-error %O %S';

# Biber wird von latexmk anhand der biblatex-Konfiguration automatisch benötigt
$biber = 'biber %O %B';

# Glossar-/Symbol-/Abkürzungsverzeichnis mit xindy erzeugen
add_cus_dep('glo', 'gls', 0, 'makeglossaries');
add_cus_dep('acn', 'acr', 0, 'makeglossaries');
add_cus_dep('slo', 'sls', 0, 'makeglossaries');
add_cus_dep('ntn', 'not', 0, 'makeglossaries');

sub makeglossaries {
    # Dateinamen und Erweiterung trennen
    my ($base_name, $path) = fileparse($_[0], qr/\.[^.]*$/);
	
    # makeglossaries ohne Shell-Interpretation aufrufen
    return system('makeglossaries', $base_name);
}

# Mehrfachausführung bis alle Verweise stabil sind
$max_repeat = 5;

# Prüft, ob das Skript auf einem CI-Server (z.B. GitHub Actions) läuft
my $flag = $ENV{'CI'} ? '--github' : '';

# Lua-Skript nach dem Build ausführen (sowohl bei Erfolg als auch bei Fehlern)
$success_cmd = "texlua scripts/log2html.lua %R $flag";
$failure_cmd = "texlua scripts/log2html.lua %R $flag";