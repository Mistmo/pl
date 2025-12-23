import os
import subprocess
import sys

def run_test(file_path):
    print(f"Running {file_path}...")
    # Adjust the path to main.exe as needed. 
    # Assuming running from project root and main.exe is in target/release/bin/
    executable = os.path.join("target", "release", "bin", "main.exe")
    
    if not os.path.exists(executable):
        print(f"Error: Executable not found at {executable}")
        return

    try:
        # Run with 'run' command
        result = subprocess.run([executable, "run", file_path], capture_output=True, text=True)
        print("Output:")
        print(result.stdout)
        if result.stderr:
            print("Errors:")
            print(result.stderr)
        print("-" * 20)
    except Exception as e:
        print(f"Failed to run test: {e}")

def main():
    test_dir = "test_cases"
    if not os.path.exists(test_dir):
        print(f"Directory {test_dir} not found.")
        return

    files = sorted([f for f in os.listdir(test_dir) if f.endswith(".cj")])
    
    for f in files:
        run_test(os.path.join(test_dir, f))

if __name__ == "__main__":
    main()
