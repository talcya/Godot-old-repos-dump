import os
from PIL import Image
import tkinter as tk
from tkinter import messagebox

def remove_transparent_padding(img):
    """Remove transparent padding from an image"""
    bbox = img.getbbox()
    if bbox:
        return img.crop(bbox)
    return img

def process_images():
    processed_count = 0
    
    for root, _, files in os.walk('.'):
        for filename in files:
            if filename.lower().endswith('.png'):
                filepath = os.path.join(root, filename)
                try:
                    with Image.open(filepath) as img:
                        if img.mode != 'RGBA':
                            img = img.convert('RGBA')
                        
                        processed_img = remove_transparent_padding(img)
                        
                        # Only save if the image was actually modified
                        if processed_img.size != img.size:
                            processed_img.save(filepath)
                            processed_count += 1
                except Exception as e:
                    print(f"Error processing {filename}: {e}")
    
    # Show popup with results
    root = tk.Tk()
    root.withdraw()  # Hide the main window
    messagebox.showinfo("Processing Complete", 
                       f"Successfully processed {processed_count} PNG images.")
    root.destroy()

if __name__ == '__main__':
    process_images()