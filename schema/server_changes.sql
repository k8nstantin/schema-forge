-- what the install changes outside schema_forge: the default databases closed to PUBLIC
REVOKE CONNECT ON DATABASE postgres, template1 FROM PUBLIC;
