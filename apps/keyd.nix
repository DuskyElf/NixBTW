# Swap caps lock and escape; control stays control.
{ ... }:
{
  services.keyd = {
    enable = true;
    keyboards = {
      default = {
        ids = [ "*" ];

        settings = {
          global = {
            macro_sequence_timeout = 10;
          };
          main = {
            capslock = "esc";
            esc = "capslock";
          };
        };
      };
    };
  };
}
