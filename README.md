Paint.io: FPGA-Based Drawing & File Management System
Project Overview
Paint.io is a sophisticated digital drawing application implemented entirely at the hardware level using Verilog on an FPGA platform. Developed between September and November 2025, this project demonstrates advanced proficiency in digital logic design, memory-mapped I/O, and complex Finite State Machine (FSM) implementation.

Key Features
1. Dual-Screen Interface Architecture
The system utilizes a specialized layout to maximize user efficiency and hardware control:

Main Menu Pane: A dedicated control region housing the File Explorer and Tool Palette.

Active Canvas Pane: A coordinate-isolated drawing area that prevents menu interactions from affecting the user's artwork.

2. Multi-File Explorer & Preview
Simultaneous Previews: The system manages memory to display live previews of 4 distinct files within the explorer.

File Selection: Users can navigate the explorer and select any previewed file to load into the active drawing state.

3. Dynamic Drawing Engine
Versatile Toolset: Includes a Pen tool with adjustable stroke widths and a Geometric Shape Generator (supporting lines, rectangles, etc.).

Color Customization: All tools support a full range of colors, allowing for real-time switching of RGB values during operation.

Safety & Utility:

Lock Feature: A hardware-level freeze that prevents further modifications to the canvas.

Global Clear: An instantaneous reset of the frame buffer to blank the canvas.

4. Advanced Navigation & State Persistence
Hierarchical FSM: The system transitions seamlessly between "Selection" (Explorer) and "Action" (Drawing) states.

Contextual Progress Saving: A "Back" button functionality allows users to return to the File Explorer from the Drawing Mode without losing their active progress, ensuring a non-linear and user-friendly workflow.

Technical Implementation
Language: Verilog.

Platform: Xilinx Vivado.

Logic Design: Built on a robust FSM architecture to handle input debouncing, coordinate mapping for the dual-screen layout, and memory address management for file previews and saves.