with Ada.Command_Line;
with Ada.Containers.Vectors;
with Ada.Directories;
with Ada.Exceptions;
with Ada.Numerics.Long_Elementary_Functions;
with Ada.Strings.Fixed;
with Ada.Strings.Unbounded; use Ada.Strings.Unbounded;
with Ada.Text_IO; use Ada.Text_IO;

procedure Obj_To_Stl is
   use type Ada.Containers.Count_Type;
   type Point is record
      X, Y, Z : Long_Float;
   end record;
   type Face is array (1 .. 3) of Positive;
   package Points is new Ada.Containers.Vectors (Positive, Point);
   package Faces is new Ada.Containers.Vectors (Positive, Face);
   package Tokens is new Ada.Containers.Vectors (Positive, Unbounded_String);
   package Real_IO is new Ada.Text_IO.Float_IO (Long_Float);
   Vertices : Points.Vector;
   Triangles : Faces.Vector;
   Input, Output : File_Type;
   Line_Number : Natural := 0;
   Result : Unbounded_String;

   function Split (Line : String) return Tokens.Vector is
      Parts : Tokens.Vector;
      Word : Unbounded_String;
   begin
      for Ch of Line loop
         exit when Ch = '#';
         if Ch = ' ' or Ch = ASCII.HT or Ch = ASCII.CR then
            if Length (Word) > 0 then
               Parts.Append (Word);
               Word := Null_Unbounded_String;
            end if;
         else
            Append (Word, Ch);
         end if;
      end loop;
      if Length (Word) > 0 then Parts.Append (Word); end if;
      return Parts;
   end Split;

   function Coordinate (Text : String) return Long_Float is
      Value : Long_Float;
   begin
      for Ch of Text loop
         if Ch not in '0' .. '9' | '+' | '-' | '.' | 'e' | 'E' then
            raise Constraint_Error with "INVALID_COORDINATE";
         end if;
      end loop;
      Value := Long_Float'Value (Text);
      if not Value'Valid or else abs Value > 1.0E6 then
         raise Constraint_Error with "COORDINATE_OUT_OF_RANGE";
      end if;
      return Value;
   end Coordinate;

   function Index_Value (Text : String) return Positive is
   begin
      for Ch of Text loop
         if Ch not in '0' .. '9' then
            raise Constraint_Error with "ONLY_POSITIVE_VERTEX_INDICES";
         end if;
      end loop;
      return Positive'Value (Text);
   end Index_Value;

   function Normal (A, B, C : Point) return Point is
      U : constant Point := (B.X - A.X, B.Y - A.Y, B.Z - A.Z);
      V : constant Point := (C.X - A.X, C.Y - A.Y, C.Z - A.Z);
      N : constant Point := (U.Y * V.Z - U.Z * V.Y,
                            U.Z * V.X - U.X * V.Z,
                            U.X * V.Y - U.Y * V.X);
      Size : constant Long_Float := Ada.Numerics.Long_Elementary_Functions.Sqrt
        (N.X * N.X + N.Y * N.Y + N.Z * N.Z);
   begin
      if Size <= 1.0E-12 then
         raise Constraint_Error with "DEGENERATE_TRIANGLE";
      end if;
      return (N.X / Size, N.Y / Size, N.Z / Size);
   end Normal;

   function Image (Value : Long_Float) return String is
      Buffer : String (1 .. 40);
   begin
      Real_IO.Put (Buffer, Value, Aft => 8, Exp => 3);
      return Ada.Strings.Fixed.Trim (Buffer, Ada.Strings.Both);
   end Image;

   function Image (Value : Point) return String is
     (Image (Value.X) & " " & Image (Value.Y) & " " & Image (Value.Z));

   procedure Add_Line (Text : String) is
   begin
      Append (Result, Text & ASCII.LF);
   end Add_Line;

begin
   if Ada.Command_Line.Argument_Count = 1 and then Ada.Command_Line.Argument (1) = "--help" then
      Put_Line ("obj_to_stl input.obj output.stl");
      return;
   end if;
   if Ada.Command_Line.Argument_Count /= 2 then
      raise Constraint_Error with "USE_HELP";
   end if;
   if Ada.Directories.Full_Name (Ada.Command_Line.Argument (1)) =
      Ada.Directories.Full_Name (Ada.Command_Line.Argument (2)) then
      raise Constraint_Error with "INPUT_AND_OUTPUT_MUST_DIFFER";
   end if;
   Open (Input, In_File, Ada.Command_Line.Argument (1));
   while not End_Of_File (Input) loop
      Line_Number := Line_Number + 1;
      declare
         Parts : constant Tokens.Vector := Split (Get_Line (Input));
      begin
         if not Parts.Is_Empty then
            if To_String (Parts (1)) = "v" and then Parts.Length = 4 then
               Vertices.Append (Point'(Coordinate (To_String (Parts (2))),
                                       Coordinate (To_String (Parts (3))),
                                       Coordinate (To_String (Parts (4)))));
            elsif To_String (Parts (1)) = "f" and then Parts.Length = 4 then
               Triangles.Append (Face'(Index_Value (To_String (Parts (2))),
                                       Index_Value (To_String (Parts (3))),
                                       Index_Value (To_String (Parts (4)))));
            else
               raise Constraint_Error with "ONLY_V_X_Y_Z_AND_F_I_J_K_SUPPORTED";
            end if;
         end if;
         if Vertices.Length > 100_000 or Triangles.Length > 100_000 then
            raise Constraint_Error with "MODEL_TOO_LARGE";
         end if;
      end;
   end loop;
   Close (Input);
   if Vertices.Is_Empty or Triangles.Is_Empty then
      raise Constraint_Error with "EMPTY_MODEL";
   end if;
   Add_Line ("solid converted");
   for Triangle of Triangles loop
      for Index of Triangle loop
         if Index > Vertices.Last_Index then
            raise Constraint_Error with "VERTEX_INDEX_OUT_OF_RANGE";
         end if;
      end loop;
      declare
         A : constant Point := Vertices (Triangle (1));
         B : constant Point := Vertices (Triangle (2));
         C : constant Point := Vertices (Triangle (3));
         N : constant Point := Normal (A, B, C);
      begin
         Add_Line ("  facet normal " & Image (N));
         Add_Line ("    outer loop");
         Add_Line ("      vertex " & Image (A));
         Add_Line ("      vertex " & Image (B));
         Add_Line ("      vertex " & Image (C));
         Add_Line ("    endloop");
         Add_Line ("  endfacet");
      end;
   end loop;
   Add_Line ("endsolid converted");
   Create (Output, Out_File, Ada.Command_Line.Argument (2));
   Put (Output, To_String (Result));
   Close (Output);
   Put_Line ("Vertices:" & Vertices.Length'Image & "; triangles:" & Triangles.Length'Image);
   Put_Line ("Saved: " & Ada.Command_Line.Argument (2));
exception
   when Error : others =>
      if Is_Open (Input) then Close (Input); end if;
      if Is_Open (Output) then Close (Output); end if;
      Put_Line (Standard_Error, "Error at/after input line" & Line_Number'Image & ": " &
                Ada.Exceptions.Exception_Message (Error));
      Ada.Command_Line.Set_Exit_Status (2);
end Obj_To_Stl;
