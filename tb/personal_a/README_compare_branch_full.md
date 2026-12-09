# A compare branch full CPU directed verification
Student ID: 2024218356. Data: 356, 113, -356.

- Program: 76 words, ROM padded to 256. Base PC 0x1000.
- Expected: 20 branch resolutions, 13 redirects, 37 writes, one ST.W, two DMEM requests and responses.
- 11 taken branches skip a wrong-path register write and ST.B/ST.H/ST.W. Correct ST.W and final LD.W establish and check unchanged data.
- Three backward-loop branch events (two taken, one not taken). Final load-to-branch dependency.
- RAW, load-use and MEM stall are diagnostic counts, not mandatory nonzero assertions. Actual wrong-path instructions may not enter the pipeline due to fetch latency; a separate continuous-fetch stress test is needed to prove active flush under those conditions.
- Golden CSV lists expected events; the Verilog testbench embeds matching expected arrays and uses the existing V09 scoreboard. Actual CSV produced only during simulation.
- Add tb_a_compare_branch_full.v to simulation sources without copying. Set top, clear generics, run all. No RTL changes.
- The package was generated and checked against previously uploaded FPGA wrapper/scoreboard interfaces; not compiled or executed with Vivado.
