library IEEE;
use IEEE.std_logic_1164.all;  
use IEEE.numeric_std.all; 

library work;
use work.pRDP.all;

-- Holds the raster back to a console's drawing time. balance is the console time still owed, in 1/32 clock.
-- The tables are a console's times for 320 pixel lines (RDP-Timing-Tests); fill, copy and loads are not timed.
entity RDP_pace is
   port 
   (
      clk1x      : in  std_logic;
      reset      : in  std_logic;
      enable     : in  std_logic;
      
      otherModes : in  tsettings_otherModes;
      fbBank     : in  unsigned(2 downto 0); -- 1 MByte bank of the pixel's color
      zBank      : in  unsigned(2 downto 0);
      viLine     : in  std_logic;            -- a video line fetch starts
      viBank     : in  unsigned(2 downto 0);
      
      pixel      : in  std_logic;            -- a pixel leaves the raster
      pixelWrite : in  std_logic;            -- a pixel is written
      
      stall      : out std_logic := '0';
      busy       : out std_logic := '0'
   );
end entity;

architecture arch of RDP_pace is

   type tBase  is array(0 to 15) of integer range 0 to 127;
   type tWrite is array(0 to 31) of integer range 0 to 127;
   type tVideo is array(0 to 63) of integer range 0 to 255;
   
   -- per pixel, index: 2-cycle, color read, Z read, same bank
   constant BASECOST : tBase := (32,32,44,44,44,44,69,79,64,64,73,73,66,66,76,83);
   -- per written pixel on top, index: 2-cycle, color read, Z read, Z write, same bank
   constant WRITECOST : tWrite := (1,1,26,46,29,39,50,70,24,24,48,69,28,30,48,71,1,1,3,16,3,5,16,43,1,1,23,49,13,19,39,69);
   -- per video line in 4 clocks, index: 2-cycle, color read, Z read, written, Z write, video in the color's bank
   constant VIDEOCOST : tVideo := (
      0,0,0,0,99,157,117,185,57,90,57,90,116,184,117,185,57,90,57,90,116,184,117,185,116,184,116,184,117,185,117,186,
      0,0,0,0,14,22,100,158,4,7,4,7,85,135,116,183,4,7,4,7,85,135,116,183,85,135,85,135,116,183,117,185);

   signal balance    : unsigned(16 downto 0) := (others => '0');
   signal costBase   : unsigned(6 downto 0) := (others => '0');
   signal costWrite  : unsigned(6 downto 0) := (others => '0');
   signal costVideo  : unsigned(7 downto 0) := (others => '0');
   signal timed      : std_logic := '0';
   signal sameZ      : std_logic := '0';
   signal sameVI     : std_logic := '0';
   signal viLine_1   : std_logic := '0';
   signal viLine_2   : std_logic := '0';
   signal drew       : std_logic := '0';
   signal wrote      : std_logic := '0';

begin 

   process (clk1x)
      variable index4 : std_logic_vector(3 downto 0);
      variable index5 : std_logic_vector(4 downto 0);
      variable index6 : std_logic_vector(5 downto 0);
      variable sum    : unsigned(16 downto 0);
   begin
      if rising_edge(clk1x) then
      
         sameZ  <= '0';
         sameVI <= '0';
         if (fbBank = zBank)  then sameZ  <= '1'; end if;
         if (fbBank = viBank) then sameVI <= '1'; end if;
         
         viLine_1 <= viLine;
         viLine_2 <= viLine_1;
         
         timed     <= not otherModes.cycleType(1);
         index4    := otherModes.cycleType(0) & otherModes.imageRead & otherModes.zCompare & sameZ;
         index5    := otherModes.cycleType(0) & otherModes.imageRead & otherModes.zCompare & otherModes.zUpdate & sameZ;
         index6    := otherModes.cycleType(0) & otherModes.imageRead & otherModes.zCompare & wrote & otherModes.zUpdate & sameVI;
         costBase  <= to_unsigned(BASECOST(to_integer(unsigned(index4))), 7);
         costWrite <= to_unsigned(WRITECOST(to_integer(unsigned(index5))), 7);
         costVideo <= to_unsigned(VIDEOCOST(to_integer(unsigned(index6))), 8);
      
         sum := balance;
         if (timed = '1' and pixel = '1') then
            sum  := sum + costBase;
            drew <= '1';
         end if;
         if (timed = '1' and pixelWrite = '1') then
            sum   := sum + costWrite;
            wrote <= '1';
         end if;
         if (viLine_2 = '1') then
            if (drew = '1') then sum := sum + (costVideo & "0000000"); end if;
            drew  <= '0';
            wrote <= '0';
         end if;
         
         if (sum > 32) then sum := sum - 32; else sum := (others => '0'); end if;
         
         stall <= '0';
         busy  <= '0';
         if (sum > 95) then stall <= '1'; end if;
         if (sum > 32) then busy  <= '1'; end if;
         
         if (reset = '1' or enable = '0') then
            sum   := (others => '0');
            drew  <= '0';
            wrote <= '0';
            stall <= '0';
            busy  <= '0';
         end if;
         
         balance <= sum;
         
      end if;
   end process;

end architecture;
