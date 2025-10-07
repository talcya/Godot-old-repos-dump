import sys
import os
from PyQt5.QtWidgets import (
    QApplication, QMainWindow, QWidget, QVBoxLayout, QHBoxLayout,
    QPushButton, QLineEdit, QTextEdit, QLabel, QFileDialog, QComboBox,
    QMessageBox
)
from PyQt5.QtGui import QFont
from PyQt5.QtCore import Qt

class DirectoryTreeApp(QMainWindow):
    """
    A PyQt application to list directory contents in a tree structure
    with exclusion and export options.
    """
    def __init__(self):
        super().__init__()
        self.setWindowTitle("Directory Tree Lister")
        self.setGeometry(100, 100, 800, 700)
        
        # --- Main Widget and Layout ---
        self.central_widget = QWidget()
        self.setCentralWidget(self.central_widget)
        self.layout = QVBoxLayout(self.central_widget)

        # To store the generated plain text tree for reuse
        self._plain_text_tree = ""

        # --- Initialize UI Components ---
        self._create_widgets()
        self._arrange_layouts()
        self._connect_signals()
        
    def _create_widgets(self):
        """Creates all the UI widgets."""
        # Directory Selection
        self.dir_label = QLabel("Selected Directory:")
        self.dir_path_edit = QLineEdit()
        self.dir_path_edit.setReadOnly(True)
        self.browse_button = QPushButton("Browse...")

        # Exclusion Input
        self.exclude_label = QLabel("Exclude Subdirectories (comma-separated):")
        self.exclude_edit = QLineEdit()
        self.exclude_edit.setPlaceholderText("e.g., node_modules, .git, venv")

        # Generate Button
        self.generate_button = QPushButton("Generate Tree")

        # Output Area
        self.output_area = QTextEdit()
        self.output_area.setReadOnly(True)
        # Use a monospaced font for proper tree alignment
        font = QFont("Courier New", 10)
        self.output_area.setFont(font)

        # Export Options
        self.export_label = QLabel("Export Format:")
        self.export_format_combo = QComboBox()
        self.export_format_combo.addItems([
            "Plain Text (.txt)",
            "Markdown (.md)",
            "Mermaid (.mmd)"
        ])
        self.export_button = QPushButton("Export to File...")

    def _arrange_layouts(self):
        """Arranges widgets in layouts."""
        # Top layout for directory selection
        dir_layout = QHBoxLayout()
        dir_layout.addWidget(self.dir_label)
        dir_layout.addWidget(self.dir_path_edit)
        dir_layout.addWidget(self.browse_button)

        # Exclusion layout
        exclude_layout = QVBoxLayout()
        exclude_layout.addWidget(self.exclude_label)
        exclude_layout.addWidget(self.exclude_edit)

        # Export layout
        export_layout = QHBoxLayout()
        export_layout.addWidget(self.export_label)
        export_layout.addWidget(self.export_format_combo)
        export_layout.addStretch()
        export_layout.addWidget(self.export_button)

        # Add all components to the main layout
        self.layout.addLayout(dir_layout)
        self.layout.addLayout(exclude_layout)
        self.layout.addWidget(self.generate_button)
        self.layout.addWidget(QLabel("Output:"))
        self.layout.addWidget(self.output_area)
        self.layout.addLayout(export_layout)

    def _connect_signals(self):
        """Connects widget signals to corresponding slots."""
        self.browse_button.clicked.connect(self.select_directory)
        self.generate_button.clicked.connect(self.display_tree)
        self.export_button.clicked.connect(self.export_to_file)

    def select_directory(self):
        """Opens a dialog to select a directory and triggers tree generation."""
        directory = QFileDialog.getExistingDirectory(self, "Select a Directory")
        if directory:
            self.dir_path_edit.setText(directory)
            self.display_tree()

    def display_tree(self):
        """Generates and displays the directory tree in the text area."""
        root_dir = self.dir_path_edit.text()
        if not root_dir or not os.path.isdir(root_dir):
            QMessageBox.warning(self, "Warning", "Please select a valid directory first.")
            return

        exclude_str = self.exclude_edit.text()
        exclusions = {item.strip() for item in exclude_str.split(',') if item.strip()}

        try:
            self._plain_text_tree = self._generate_tree_structure(root_dir, exclusions)
            self.output_area.setText(self._plain_text_tree)
        except Exception as e:
            QMessageBox.critical(self, "Error", f"An error occurred while generating the tree:\n{e}")

    def _generate_tree_structure(self, root_path, exclusions):
        """Generates the plain text tree representation."""
        tree_lines = [f"{os.path.basename(root_path)}/"]
        
        def recurse_tree(directory, prefix, exclude_set):
            """Recursive helper to build the tree."""
            # Get entries and filter out excluded ones at this level
            try:
                entries = os.listdir(directory)
            except OSError:
                return []
            
            filtered_entries = [e for e in entries if e not in exclude_set]
            
            # Sort entries: directories first, then files, all alphabetically
            filtered_entries.sort(key=lambda x: (not os.path.isdir(os.path.join(directory, x)), x.lower()))

            lines = []
            for i, entry in enumerate(filtered_entries):
                is_last = (i == len(filtered_entries) - 1)
                connector = "└── " if is_last else "├── "
                
                path = os.path.join(directory, entry)
                
                if os.path.isdir(path):
                    lines.append(f"{prefix}{connector}{entry}/")
                    extension = "    " if is_last else "│   "
                    lines.extend(recurse_tree(path, prefix + extension, exclude_set))
                else:
                    lines.append(f"{prefix}{connector}{entry}")
            return lines

        tree_lines.extend(recurse_tree(root_path, "", exclusions))
        return "\n".join(tree_lines)
    
    def _generate_mermaid_structure(self, root_path, exclusions):
        """Generates a Mermaid flowchart string."""
        lines = ["flowchart TD"]
        # Use a counter for unique node IDs to handle files with the same name in different dirs
        node_counter = 0

        def recurse_mermaid(directory, parent_id, parent_name, exclude_set):
            nonlocal node_counter
            
            try:
                entries = os.listdir(directory)
            except OSError:
                return []

            filtered_entries = [e for e in entries if e not in exclude_set]
            filtered_entries.sort(key=lambda x: (not os.path.isdir(os.path.join(directory, x)), x.lower()))

            mermaid_lines = []
            for entry in filtered_entries:
                node_counter += 1
                child_id = f"id{node_counter}"
                
                # Mermaid doesn't like special characters in node text, so we quote it
                mermaid_lines.append(f'    {parent_id}["{parent_name}"] --> {child_id}["{entry}"]')
                
                path = os.path.join(directory, entry)
                if os.path.isdir(path):
                    mermaid_lines.extend(recurse_mermaid(path, child_id, entry, exclude_set))
            return mermaid_lines

        root_name = os.path.basename(root_path)
        lines.extend(recurse_mermaid(root_path, "id0", root_name, exclusions))
        return "\n".join(lines)

    def export_to_file(self):
        """Exports the content to a file based on the selected format."""
        if not self.output_area.toPlainText():
            QMessageBox.warning(self, "Warning", "There is no content to export. Please generate a tree first.")
            return

        selected_format = self.export_format_combo.currentText()
        root_dir = self.dir_path_edit.text()
        default_filename = os.path.basename(root_dir) or "directory_tree"

        if "Plain Text" in selected_format:
            content = self._plain_text_tree
            file_filter = "Text files (*.txt)"
            default_suffix = ".txt"
        elif "Markdown" in selected_format:
            content = f"```\n{self._plain_text_tree}\n```"
            file_filter = "Markdown files (*.md)"
            default_suffix = ".md"
        elif "Mermaid" in selected_format:
            exclude_str = self.exclude_edit.text()
            exclusions = {item.strip() for item in exclude_str.split(',') if item.strip()}
            mermaid_data = self._generate_mermaid_structure(root_dir, exclusions)
            content = f"```mermaid\n{mermaid_data}\n```"
            file_filter = "Mermaid files (*.mmd)"
            default_suffix = ".mmd"
        else:
            return

        file_path, _ = QFileDialog.getSaveFileName(
            self, 
            "Save File", 
            f"{default_filename}{default_suffix}", 
            file_filter
        )

        if file_path:
            try:
                with open(file_path, 'w', encoding='utf-8') as f:
                    f.write(content)
                QMessageBox.information(self, "Success", f"File saved successfully to:\n{file_path}")
            except Exception as e:
                QMessageBox.critical(self, "Error", f"Failed to save file:\n{e}")

if __name__ == "__main__":
    app = QApplication(sys.argv)
    main_win = DirectoryTreeApp()
    main_win.show()
    sys.exit(app.exec_())